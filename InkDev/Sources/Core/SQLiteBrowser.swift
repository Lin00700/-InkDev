import Foundation
import SQLite3

// MARK: - 模型

struct SQLiteTableInfo: Identifiable {
    let id = UUID()
    let name: String
    let type: String
    let sql: String
    let rowCount: Int?
}

struct SQLiteColumnInfo: Identifiable {
    let id = UUID()
    let index: Int
    let name: String
    let type: String
    let notNull: Bool
    let defaultValue: String?
    let primaryKey: Bool
}

struct SQLiteIndexInfo: Identifiable {
    let id = UUID()
    let name: String
    let unique: Bool
    let columns: [String]
}

struct SQLiteQueryResult {
    let columns: [String]
    let rows: [[String]]
    let elapsed: Double
    let error: String?
    let isSelect: Bool

    var rowCount: Int { rows.count }
}

// MARK: - 数据库

final class SQLiteDatabase {
    private var handle: OpaquePointer?
    let fileName: String
    let fileSize: Int
    private(set) var openError: String?

    init?(url: URL) {
        fileName = url.lastPathComponent
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        fileSize = (attributes?[.size] as? Int) ?? 0
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX
        let status = sqlite3_open_v2(url.path, &handle, flags, nil)
        if status != SQLITE_OK {
            openError = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "无法打开数据库（错误码 \(status)）"
            if let handle = handle { sqlite3_close(handle) }
            self.handle = nil
            return nil
        }
        sqlite3_busy_timeout(handle, 1500)
    }

    deinit {
        close()
    }

    func close() {
        if let handle = handle {
            sqlite3_close(handle)
            self.handle = nil
        }
    }

    // MARK: 表

    func tables() -> [SQLiteTableInfo] {
        let result = query("SELECT name, type, COALESCE(sql, '') FROM sqlite_master WHERE type IN ('table','view') AND name NOT LIKE 'sqlite_%' ORDER BY type, name")
        guard result.error == nil else { return [] }
        var list: [SQLiteTableInfo] = []
        for row in result.rows {
            guard row.count >= 3 else { continue }
            let name = row[0]
            let type = row[1]
            let sql = row[2]
            var count: Int? = nil
            if type == "table" {
                let countResult = query("SELECT COUNT(*) FROM \(quote(name))")
                if let first = countResult.rows.first?.first { count = Int(first) }
            }
            list.append(SQLiteTableInfo(name: name, type: type, sql: sql, rowCount: count))
        }
        return list
    }

    func columns(of table: String) -> [SQLiteColumnInfo] {
        let result = query("PRAGMA table_info(\(quote(table)))")
        guard result.error == nil else { return [] }
        var list: [SQLiteColumnInfo] = []
        for row in result.rows {
            guard row.count >= 6 else { continue }
            list.append(SQLiteColumnInfo(index: Int(row[0]) ?? 0,
                                         name: row[1],
                                         type: row[2],
                                         notNull: row[3] == "1",
                                         defaultValue: row[4] == "NULL" ? nil : row[4],
                                         primaryKey: row[5] != "0"))
        }
        return list
    }

    func indexes(of table: String) -> [SQLiteIndexInfo] {
        let result = query("PRAGMA index_list(\(quote(table)))")
        guard result.error == nil else { return [] }
        var list: [SQLiteIndexInfo] = []
        for row in result.rows {
            guard row.count >= 3 else { continue }
            let name = row[1]
            let unique = row[2] == "1"
            let info = query("PRAGMA index_info(\(quote(name)))")
            let columns = info.rows.compactMap { $0.count >= 3 ? $0[2] : nil }
            list.append(SQLiteIndexInfo(name: name, unique: unique, columns: columns))
        }
        return list
    }

    func createSQL(of table: String) -> String? {
        let result = query("SELECT sql FROM sqlite_master WHERE name = \(literal(table)) LIMIT 1")
        return result.rows.first?.first
    }

    // MARK: 分页

    func page(table: String, offset: Int, limit: Int) -> SQLiteQueryResult {
        let safeLimit = max(1, min(limit, 500))
        let safeOffset = max(0, offset)
        return query("SELECT * FROM \(quote(table)) LIMIT \(safeLimit) OFFSET \(safeOffset)")
    }

    // MARK: 只读查询

    func query(_ sql: String) -> SQLiteQueryResult {
        let started = Date()
        guard let handle = handle else {
            return SQLiteQueryResult(columns: [], rows: [], elapsed: 0, error: openError ?? "数据库未打开。", isSelect: true)
        }
        let trimmed = sql.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return SQLiteQueryResult(columns: [], rows: [], elapsed: 0, error: "SQL 为空。", isSelect: true)
        }
        let upper = trimmed.uppercased()
        let allowed = ["SELECT", "PRAGMA", "WITH", "EXPLAIN"]
        guard allowed.contains(where: { upper.hasPrefix($0) }) else {
            return SQLiteQueryResult(columns: [], rows: [], elapsed: 0,
                                     error: "为了不改动你的数据库，只允许 SELECT / PRAGMA / WITH / EXPLAIN 查询。",
                                     isSelect: true)
        }
        var withoutTrailer = trimmed
        if withoutTrailer.hasSuffix(";") { withoutTrailer.removeLast() }
        if withoutTrailer.contains(";") {
            return SQLiteQueryResult(columns: [], rows: [], elapsed: 0,
                                     error: "一次只能执行一条语句。", isSelect: true)
        }

        var statement: OpaquePointer?
        let prepareStatus = sqlite3_prepare_v2(handle, withoutTrailer, -1, &statement, nil)
        guard prepareStatus == SQLITE_OK, let statement = statement else {
            let message = String(cString: sqlite3_errmsg(handle))
            if statement != nil { sqlite3_finalize(statement) }
            return SQLiteQueryResult(columns: [], rows: [], elapsed: Date().timeIntervalSince(started) * 1000,
                                     error: "SQL 语法错误：\(message)", isSelect: true)
        }
        defer { sqlite3_finalize(statement) }

        var columns: [String] = []
        let columnCount = sqlite3_column_count(statement)
        for index in 0..<columnCount {
            if let name = sqlite3_column_name(statement, index) {
                columns.append(String(cString: name))
            } else {
                columns.append("列 \(index + 1)")
            }
        }

        var rows: [[String]] = []
        var guardCount = 0
        while sqlite3_step(statement) == SQLITE_ROW {
            var row: [String] = []
            for index in 0..<columnCount {
                row.append(valueDescription(statement: statement, column: index))
            }
            rows.append(row)
            guardCount += 1
            if guardCount >= 20_000 { break }
        }
        let elapsed = Date().timeIntervalSince(started) * 1000
        if sqlite3_errcode(handle) != SQLITE_OK && sqlite3_errcode(handle) != SQLITE_DONE && rows.isEmpty {
            let message = String(cString: sqlite3_errmsg(handle))
            return SQLiteQueryResult(columns: columns, rows: rows, elapsed: elapsed, error: message, isSelect: true)
        }
        return SQLiteQueryResult(columns: columns, rows: rows, elapsed: elapsed, error: nil, isSelect: true)
    }

    private func valueDescription(statement: OpaquePointer?, column: Int32) -> String {
        switch sqlite3_column_type(statement, column) {
        case SQLITE_NULL:
            return "NULL"
        case SQLITE_INTEGER:
            return String(sqlite3_column_int64(statement, column))
        case SQLITE_FLOAT:
            return String(sqlite3_column_double(statement, column))
        case SQLITE_BLOB:
            let bytes = sqlite3_column_bytes(statement, column)
            if let blob = sqlite3_column_blob(statement, column) {
                let data = Data(bytes: blob, count: Int(bytes))
                return "<BLOB \(bytes) 字节 " + data.prefix(8).map { String(format: "%02X", $0) }.joined(separator: " ") + ">"
            }
            return "<BLOB \(bytes) 字节>"
        default:
            if let text = sqlite3_column_text(statement, column) {
                return String(cString: text)
            }
            return ""
        }
    }

    // MARK: 导出

    func exportCSV(table: String) -> String {
        let result = query("SELECT * FROM \(quote(table))")
        var lines: [String] = []
        lines.append(result.columns.map(csvEscape).joined(separator: ","))
        for row in result.rows {
            lines.append(row.map(csvEscape).joined(separator: ","))
        }
        return lines.joined(separator: "\n")
    }

    func exportJSON(table: String) -> String {
        let result = query("SELECT * FROM \(quote(table))")
        var array: [[String: Any]] = []
        for row in result.rows {
            var object: [String: Any] = [:]
            for (index, column) in result.columns.enumerated() where index < row.count {
                object[column] = row[index] == "NULL" ? (NSNull() as Any) : row[index]
            }
            array.append(object)
        }
        guard let data = try? JSONSerialization.data(withJSONObject: array,
                                                     options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else {
            return "[]"
        }
        return String(data: data, encoding: .utf8) ?? "[]"
    }

    func exportObject(table: String) -> Any {
        let result = query("SELECT * FROM \(quote(table))")
        var array: [[String: Any]] = []
        for row in result.rows {
            var object: [String: Any] = [:]
            for (index, column) in result.columns.enumerated() where index < row.count {
                object[column] = row[index] == "NULL" ? (NSNull() as Any) : row[index]
            }
            array.append(object)
        }
        return array
    }

    // MARK: 工具

    private func quote(_ identifier: String) -> String {
        return "\"" + identifier.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    private func literal(_ value: String) -> String {
        return "'" + value.replacingOccurrences(of: "'", with: "''") + "'"
    }

    private func csvEscape(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }
}
