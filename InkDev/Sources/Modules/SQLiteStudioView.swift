import SwiftUI

// MARK: - 视图模型

final class SQLiteStudioModel: ObservableObject {
    @Published var database: SQLiteDatabase?
    @Published var tables: [SQLiteTableInfo] = []
    @Published var selectedTable: String?
    @Published var columns: [SQLiteColumnInfo] = []
    @Published var indexes: [SQLiteIndexInfo] = []
    @Published var createSQL: String = ""
    @Published var pageResult: SQLiteQueryResult?
    @Published var queryResult: SQLiteQueryResult?
    @Published var queryText = "SELECT * FROM "
    @Published var offset = 0
    @Published var pageSize = 50
    @Published var totalRows: Int?
    @Published var isBusy = false
    @Published var errorMessage: String?
    @Published var statusMessage: String?

    func open(url: URL) {
        isBusy = true
        errorMessage = nil
        DispatchQueue.global(qos: .userInitiated).async {
            let database = SQLiteDatabase(url: url)
            let tables = database?.tables() ?? []
            DispatchQueue.main.async {
                self.isBusy = false
                guard let database = database else {
                    self.errorMessage = "打不开这个数据库：确认它是 SQLite 文件，而不是加密库或 WAL 之外的格式。"
                    return
                }
                self.database = database
                self.tables = tables
                self.statusMessage = "已打开 \(url.lastPathComponent)：\(tables.count) 张表 / 视图"
                if let first = tables.first(where: { $0.type == "table" }) ?? tables.first {
                    self.select(first.name)
                }
            }
        }
    }

    func loadSample() {
        guard let url = SampleLibrary.sqlite else {
            errorMessage = "内置示例数据库缺失。"
            return
        }
        open(url: url)
    }

    func select(_ table: String) {
        guard let database = database else { return }
        selectedTable = table
        columns = database.columns(of: table)
        indexes = database.indexes(of: table)
        createSQL = database.createSQL(of: table) ?? ""
        offset = 0
        totalRows = tables.first(where: { $0.name == table })?.rowCount
        queryText = "SELECT * FROM \"" + table + "\" LIMIT 50"
        queryResult = nil
        loadPage()
    }

    func loadPage() {
        guard let database = database, let table = selectedTable else { return }
        let result = database.page(table: table, offset: offset, limit: pageSize)
        pageResult = result
        if let error = result.error {
            errorMessage = error
        }
    }

    func nextPage() {
        guard let total = totalRows else {
            offset += pageSize
            loadPage()
            return
        }
        guard offset + pageSize < total else { return }
        offset += pageSize
        loadPage()
    }

    func previousPage() {
        guard offset > 0 else { return }
        offset = max(0, offset - pageSize)
        loadPage()
    }

    func runQuery() {
        guard let database = database else { return }
        isBusy = true
        let sql = queryText
        DispatchQueue.global(qos: .userInitiated).async {
            let result = database.query(sql)
            DispatchQueue.main.async {
                self.isBusy = false
                self.queryResult = result
                if let error = result.error {
                    self.errorMessage = error
                } else {
                    self.statusMessage = "查询完成：\(result.rowCount) 行，\(String(format: "%.1f", result.elapsed)) ms"
                }
            }
        }
    }

    func export(_ format: String) {
        guard let database = database, let table = selectedTable else { return }
        let content: String
        let ext: String
        if format == "CSV" {
            content = database.exportCSV(table: table)
            ext = "csv"
        } else {
            content = database.exportJSON(table: table)
            ext = "json"
        }
        if let url = FileStore.writeExport(name: "\(table).\(ext)", text: content) {
            statusMessage = "已导出：\(url.lastPathComponent)"
        } else {
            errorMessage = "导出失败。"
        }
    }

    func close() {
        database?.close()
        database = nil
        tables = []
        selectedTable = nil
        columns = []
        indexes = []
        pageResult = nil
        queryResult = nil
        statusMessage = nil
        errorMessage = nil
    }
}

// MARK: - 页面

struct SQLiteStudioView: View {
    @StateObject private var model = SQLiteStudioModel()

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 14) {
                FeatureHeader(seal: "库",
                              title: "SQLite 数据库浏览器",
                              subtitle: "只读打开 .sqlite / .db：表结构、索引、分页浏览、只读 SQL、CSV / JSON 导出",
                              badge: "只读")
                StepGuideView(title: "只读，不会改你的库", steps: [
                    "导入 .sqlite / .db；文件只以 READONLY 模式打开。",
                    "点表名浏览结构与行数据，翻页看大表。",
                    "SQL 区只允许 SELECT / PRAGMA / WITH / EXPLAIN，且一次一条。"
                ])

                HStack(spacing: 8) {
                    SampleButton(title: "加载示例数据库", subtitle: "3 张表 · 索引 · 中文数据") {
                        model.loadSample()
                    }
                    Spacer(minLength: 0)
                    FileImportButton(kind: .sqlite, label: "导入数据库") { url in
                        model.open(url: url)
                    }
                }

                if model.isBusy { BusyStrip(text: "正在读取数据库结构…") }
                if let error = model.errorMessage { InkNotice(level: .danger, text: error) }
                if let status = model.statusMessage { InkNotice(level: .info, text: status) }

                if model.database != nil {
                    tablePicker
                    if let selected = model.selectedTable {
                        schemaCard(selected)
                        dataCard(selected)
                    }
                    sqlCard
                } else if !model.isBusy {
                    InkEmptyState(icon: "cylinder.split.1x2", title: "还没有打开数据库",
                                  message: "导入 SQLite 文件，或用示例体验表结构、分页与只读查询。")
                }

                GlossaryLink(detail: "SQLite、主键、索引、WAL、只读查询…点开看")
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 26)
        }
    }

    private var tablePicker: some View {
        VStack(alignment: .leading, spacing: 7) {
            InkSectionTitle(title: "表 / 视图", hint: "\(model.tables.count) 个")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(model.tables) { table in
                        Button {
                            model.select(table.name)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(table.name)
                                    .font(InkFont.mono(10))
                                    .foregroundColor(model.selectedTable == table.name ? InkColor.paper : InkColor.ink)
                                    .lineLimit(1)
                                Text(table.type == "view" ? "视图" : "\(table.rowCount ?? 0) 行")
                                    .font(InkFont.body(8.2))
                                    .foregroundColor(model.selectedTable == table.name ? InkColor.paper.opacity(0.8) : InkColor.inkFaint)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(model.selectedTable == table.name ? InkColor.cinnabar : InkColor.paperRaised)
                                    .overlay(RoundedRectangle(cornerRadius: 8)
                                        .stroke(model.selectedTable == table.name ? Color.clear : InkColor.lineFaint, lineWidth: 0.7))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .inkCard()
    }

    private func schemaCard(_ table: String) -> some View {
        FoldCard(title: "结构 · \(table)", subtitle: "\(model.columns.count) 列 · \(model.indexes.count) 索引", initiallyExpanded: false) {
            ForEach(model.columns) { column in
                HStack(spacing: 6) {
                    Text(column.name)
                        .font(InkFont.mono(9.8))
                        .foregroundColor(InkColor.ink)
                    if column.primaryKey {
                        RiskPill(text: "主键", color: InkColor.gold)
                    }
                    if column.notNull {
                        RiskPill(text: "NOT NULL", color: InkColor.inkFaint)
                    }
                    Spacer(minLength: 0)
                    Text(column.type.isEmpty ? "—" : column.type)
                        .font(InkFont.mono(8.8))
                        .foregroundColor(InkColor.inkFaint)
                }
                .padding(.vertical, 2.5)
            }
            if !model.indexes.isEmpty {
                InkDivider().padding(.vertical, 3)
                ForEach(model.indexes) { index in
                    HStack(spacing: 5) {
                        Image(systemName: index.unique ? "star.circle" : "circle")
                            .font(.system(size: 9))
                            .foregroundColor(InkColor.gold)
                        Text(index.name)
                            .font(InkFont.mono(8.8))
                            .foregroundColor(InkColor.inkSoft)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        Text(index.columns.joined(separator: ", "))
                            .font(InkFont.body(8.5))
                            .foregroundColor(InkColor.inkFaint)
                            .lineLimit(1)
                    }
                    .padding(.vertical, 2)
                }
            }
            if !model.createSQL.isEmpty {
                InkCodeBlock(text: model.createSQL, maxHeight: 140)
            }
        }
    }

    private func dataCard(_ table: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                InkSectionTitle(title: "数据", hint: "第 \(model.offset + 1) 行起")
                Spacer(minLength: 0)
                InkTapButton(title: "上一页", icon: "chevron.left") { model.previousPage() }
                InkTapButton(title: "下一页", icon: "chevron.right") { model.nextPage() }
            }
            if let result = model.pageResult, !result.rows.isEmpty {
                ScrollView(.horizontal, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 0) {
                            ForEach(result.columns.indices, id: \.self) { index in
                                Text(result.columns[index])
                                    .font(InkFont.label(9))
                                    .foregroundColor(InkColor.cinnabar)
                                    .frame(width: 118, alignment: .leading)
                                    .padding(.vertical, 4)
                            }
                        }
                        InkDivider()
                        ForEach(result.rows.indices, id: \.self) { rowIndex in
                            HStack(spacing: 0) {
                                ForEach(result.rows[rowIndex].indices, id: \.self) { columnIndex in
                                    Text(result.rows[rowIndex][columnIndex])
                                        .font(InkFont.mono(8.8))
                                        .foregroundColor(result.rows[rowIndex][columnIndex] == "NULL" ? InkColor.inkFaint : InkColor.inkSoft)
                                        .lineLimit(2)
                                        .frame(width: 118, alignment: .leading)
                                        .padding(.vertical, 3)
                                }
                            }
                            if rowIndex < result.rows.count - 1 {
                                Rectangle().fill(InkColor.lineFaint.opacity(0.5)).frame(height: 0.5)
                            }
                        }
                    }
                }
                .frame(maxHeight: 360)
                Text("显示 \(result.rows.count) 行 · \(String(format: "%.1f", result.elapsed)) ms" + (model.totalRows.map { " · 共 \($0) 行" } ?? ""))
                    .font(InkFont.body(8.8))
                    .foregroundColor(InkColor.inkFaint)
            } else {
                Text(model.pageResult?.error ?? "这张表没有数据。")
                    .font(InkFont.body(10.2))
                    .foregroundColor(InkColor.inkFaint)
            }
            HStack(spacing: 8) {
                InkTapButton(title: "导出 CSV", icon: "tablecells") { model.export("CSV") }
                InkTapButton(title: "导出 JSON", icon: "curlybraces") { model.export("JSON") }
                Spacer(minLength: 0)
            }
        }
        .inkCard()
    }

    private var sqlCard: some View {
        FoldCard(title: "只读 SQL", subtitle: "SELECT / PRAGMA / WITH / EXPLAIN") {
            TextEditor(text: $model.queryText)
                .font(InkFont.mono(10))
                .frame(minHeight: 90)
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 8).fill(InkColor.paperDeep.opacity(0.35)))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(InkColor.lineFaint, lineWidth: 0.8))
            HStack {
                InkTapButton(title: model.isBusy ? "执行中…" : "执行", icon: "play", filled: true) { model.runQuery() }
                Spacer(minLength: 0)
            }
            if let result = model.queryResult {
                if let error = result.error {
                    InkNotice(level: .danger, text: error)
                } else {
                    Text("\(result.rowCount) 行 · \(String(format: "%.1f", result.elapsed)) ms")
                        .font(InkFont.body(9))
                        .foregroundColor(InkColor.inkFaint)
                    ScrollView(.horizontal, showsIndicators: true) {
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(spacing: 0) {
                                ForEach(result.columns.indices, id: \.self) { index in
                                    Text(result.columns[index])
                                        .font(InkFont.label(9))
                                        .foregroundColor(InkColor.cinnabar)
                                        .frame(width: 118, alignment: .leading)
                                }
                            }
                            InkDivider()
                            ForEach(result.rows.prefix(100).indices, id: \.self) { rowIndex in
                                HStack(spacing: 0) {
                                    ForEach(result.rows[rowIndex].indices, id: \.self) { columnIndex in
                                        Text(result.rows[rowIndex][columnIndex])
                                            .font(InkFont.mono(8.8))
                                            .foregroundColor(InkColor.inkSoft)
                                            .lineLimit(1)
                                            .frame(width: 118, alignment: .leading)
                                    }
                                }
                                .padding(.vertical, 2.5)
                            }
                        }
                    }
                    .frame(maxHeight: 260)
                }
            }
        }
    }
}
