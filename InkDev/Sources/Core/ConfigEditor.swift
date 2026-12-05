import Foundation

// MARK: - 配置文档

enum ConfigFormat: String, CaseIterable {
    case xmlPlist = "XML plist"
    case binaryPlist = "二进制 plist"
    case json = "JSON"

    var short: String {
        switch self {
        case .xmlPlist: return "XML"
        case .binaryPlist: return "Binary"
        case .json: return "JSON"
        }
    }
}

struct ConfigEntry: Identifiable {
    let id = UUID()
    var key: String
    var type: ConfigValueType
    var text: String
    var originalKey: String
    var originalText: String
    var originalType: ConfigValueType

    var isDirty: Bool { key != originalKey || text != originalText || type != originalType }
}

enum ConfigValueType: String, CaseIterable {
    case string = "字符串"
    case boolean = "布尔"
    case integer = "整数"
    case real = "小数"
    case date = "日期"
    case data = "数据"
    case array = "数组"
    case dictionary = "字典"

    var symbol: String {
        switch self {
        case .string: return "textformat"
        case .boolean: return "switch.2"
        case .integer: return "number"
        case .real: return "number.circle"
        case .date: return "calendar"
        case .data: return "doc.fill"
        case .array: return "list.bullet"
        case .dictionary: return "curlybraces"
        }
    }
}

struct ConfigDocument {
    let fileName: String
    let sourceFormat: ConfigFormat
    let object: Any
    let fileSize: Int

    var dictionary: [String: Any]? { object as? [String: Any] }
    var array: [Any]? { object as? [Any] }
}

struct EntitlementDiffRow: Identifiable {
    let id = UUID()
    let key: String
    let left: String
    let right: String
    let change: DiffChange
}

// MARK: - 编辑器

enum ConfigEditor {

    // MARK: 打开与识别

    static func open(url: URL) -> (document: ConfigDocument?, error: String?) {
        guard let data = FileStore.data(url) else {
            return (nil, "读不到文件。")
        }
        return open(data: data, fileName: url.lastPathComponent)
    }

    static func open(data: Data, fileName: String) -> (document: ConfigDocument?, error: String?) {
        if data.starts(with: Data("bplist00".utf8)) {
            var format = PropertyListSerialization.PropertyListFormat.binary
            if let object = try? PropertyListSerialization.propertyList(from: data, options: [], format: &format) {
                return (ConfigDocument(fileName: fileName, sourceFormat: .binaryPlist,
                                       object: object, fileSize: data.count), nil)
            }
            return (nil, "看起来是二进制 plist，但解析失败：文件可能被截断。")
        }
        if let text = String(data: data, encoding: .utf8) {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("<?xml") || trimmed.hasPrefix("<plist") || trimmed.hasPrefix("<dict") {
                var format = PropertyListSerialization.PropertyListFormat.xml
                if let object = try? PropertyListSerialization.propertyList(from: data, options: [], format: &format) {
                    return (ConfigDocument(fileName: fileName, sourceFormat: .xmlPlist,
                                           object: object, fileSize: data.count), nil)
                }
                return (nil, "XML plist 格式不合法：检查标签是否闭合、是否混入多余字符。")
            }
            if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
                guard let jsonData = trimmed.data(using: .utf8),
                      let object = try? JSONSerialization.jsonObject(with: jsonData, options: [.fragmentsAllowed]) else {
                    return (nil, "JSON 解析失败：检查引号、逗号与括号是否配对。")
                }
                return (ConfigDocument(fileName: fileName, sourceFormat: .json,
                                       object: object, fileSize: data.count), nil)
            }
        }
        // 兜底：当 plist 再试一次（有些文件开头没有声明）
        var format = PropertyListSerialization.PropertyListFormat.xml
        if let object = try? PropertyListSerialization.propertyList(from: data, options: [], format: &format) {
            return (ConfigDocument(fileName: fileName, sourceFormat: .xmlPlist,
                                   object: object, fileSize: data.count), nil)
        }
        return (nil, "无法识别格式：支持 XML / 二进制 plist 与 JSON。")
    }

    // MARK: 顶层条目

    static func entries(from object: Any) -> [ConfigEntry] {
        guard let dict = object as? [String: Any] else { return [] }
        return dict.keys.sorted().map { key in
            let value = dict[key]
            let type = valueType(value)
            let text = valueText(value, type: type)
            return ConfigEntry(key: key, type: type, text: text,
                               originalKey: key, originalText: text, originalType: type)
        }
    }

    static func valueType(_ value: Any?) -> ConfigValueType {
        guard let value = value else { return .string }
        if value is Bool { return .boolean }
        if value is Int { return .integer }
        if value is Double || value is Float { return .real }
        if value is Date { return .date }
        if value is Data { return .data }
        if value is [Any] { return .array }
        if value is [String: Any] { return .dictionary }
        return .string
    }

    static func valueText(_ value: Any?, type: ConfigValueType) -> String {
        guard let value = value else { return "" }
        switch type {
        case .boolean:
            return ((value as? Bool) ?? false) ? "true" : "false"
        case .integer:
            return String(describing: value)
        case .real:
            return String(describing: value)
        case .date:
            if let date = value as? Date {
                let formatter = ISO8601DateFormatter()
                return formatter.string(from: date)
            }
            return String(describing: value)
        case .data:
            if let data = value as? Data { return data.base64EncodedString() }
            return String(describing: value)
        case .array, .dictionary:
            if let text = FormatTool.prettyJSON(FormatTool.jsonCompatible(value)) {
                return text
            }
            return String(describing: value)
        case .string:
            return value as? String ?? String(describing: value)
        }
    }

    /// 把编辑后的条目写回字典；返回错误列表（类型不合法时保留原值）
    static func dictionary(from entries: [ConfigEntry]) -> (dict: [String: Any], errors: [String]) {
        var dict: [String: Any] = [:]
        var errors: [String] = []
        for entry in entries {
            let key = entry.key.trimmingCharacters(in: .whitespacesAndNewlines)
            if key.isEmpty {
                errors.append("有空键名，已跳过。")
                continue
            }
            switch entry.type {
            case .string:
                dict[key] = entry.text
            case .boolean:
                let lower = entry.text.trimmingCharacters(in: .whitespaces).lowercased()
                dict[key] = (lower == "true" || lower == "1" || lower == "yes")
            case .integer:
                if let value = Int(entry.text.trimmingCharacters(in: .whitespaces)) {
                    dict[key] = value
                } else {
                    errors.append("「\(key)」需要整数，当前是「\(entry.text)」，已按 0 写入。")
                    dict[key] = 0
                }
            case .real:
                if let value = Double(entry.text.trimmingCharacters(in: .whitespaces)) {
                    dict[key] = value
                } else {
                    errors.append("「\(key)」需要小数，当前是「\(entry.text)」，已按 0 写入。")
                    dict[key] = 0.0
                }
            case .date:
                if let date = ISO8601DateFormatter().date(from: entry.text.trimmingCharacters(in: .whitespaces)) {
                    dict[key] = date
                } else {
                    errors.append("「\(key)」的日期要写成 ISO8601（如 2026-12-05T10:00:00Z）。")
                }
            case .data:
                if let data = Data(base64Encoded: entry.text.trimmingCharacters(in: .whitespacesAndNewlines)) {
                    dict[key] = data
                } else {
                    errors.append("「\(key)」的数据需要 Base64，当前解析失败。")
                }
            case .array, .dictionary:
                if let data = entry.text.data(using: .utf8),
                   let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) {
                    if entry.type == .array && !(object is [Any]) {
                        errors.append("「\(key)」声明为数组，但内容不是 JSON 数组。")
                    } else if entry.type == .dictionary && !(object is [String: Any]) {
                        errors.append("「\(key)」声明为字典，但内容不是 JSON 对象。")
                    } else {
                        dict[key] = FormatTool.plistCompatible(object)
                    }
                } else {
                    errors.append("「\(key)」不是合法 JSON：检查引号与逗号。")
                }
            }
        }
        return (dict, errors)
    }

    // MARK: 导出

    static func export(object: Any, to format: ConfigFormat, fileName: String) -> (url: URL?, error: String?) {
        let data: Data
        switch format {
        case .json:
            let compatible = FormatTool.jsonCompatible(object)
            guard JSONSerialization.isValidJSONObject(compatible),
                  let json = try? JSONSerialization.data(withJSONObject: compatible,
                                                         options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else {
                return (nil, "内容里有 JSON 无法表示的类型（如 Date / Data），请先转成约定字段。")
            }
            data = json
        case .xmlPlist, .binaryPlist:
            guard PropertyListSerialization.propertyList(object, isValidFor: format == .xmlPlist ? .xml : .binary) else {
                return (nil, "内容不符合 plist 规则：顶层必须是字典或数组，且只含 plist 支持的类型。")
            }
            guard let serialized = try? PropertyListSerialization.data(fromPropertyList: object,
                                                                       format: format == .xmlPlist ? .xml : .binary,
                                                                       options: 0) else {
                return (nil, "plist 序列化失败。")
            }
            data = serialized
        }
        let base = fileName.components(separatedBy: ".").first ?? fileName
        let ext: String
        switch format {
        case .json: ext = "json"
        case .xmlPlist: ext = "plist"
        case .binaryPlist: ext = "bplist"
        }
        guard let url = FileStore.writeExport(name: base + "." + ext, data: data) else {
            return (nil, "写入导出目录失败。")
        }
        return (url, nil)
    }

    /// JSON ↔ plist 文本互转（给「粘贴转换」区用）
    static func convert(text: String, from: ConfigFormat, to: ConfigFormat) -> (output: String?, error: String?) {
        guard let data = text.data(using: .utf8) else { return (nil, "文本编码错误。") }
        let openResult = open(data: data, fileName: "input")
        guard let document = openResult.document else {
            return (nil, openResult.error)
        }
        switch to {
        case .json:
            let compatible = FormatTool.jsonCompatible(document.object)
            guard JSONSerialization.isValidJSONObject(compatible), let json = FormatTool.prettyJSON(compatible) else {
                return (nil, "无法转成 JSON。")
            }
            return (json, nil)
        case .xmlPlist, .binaryPlist:
            guard PropertyListSerialization.propertyList(document.object, isValidFor: to == .xmlPlist ? .xml : .binary),
                  let plistData = try? PropertyListSerialization.data(fromPropertyList: document.object,
                                                                      format: to == .xmlPlist ? .xml : .binary,
                                                                      options: 0) else {
                return (nil, "无法转成 plist。")
            }
            if to == .xmlPlist {
                return (String(data: plistData, encoding: .utf8), nil)
            }
            return (plistData.base64EncodedString(), nil)
        }
    }

    // MARK: Entitlements 对比

    static func diffEntitlements(left: [String: Any], right: [String: Any]) -> [EntitlementDiffRow] {
        var rows: [EntitlementDiffRow] = []
        let leftKeys = Set(left.keys)
        let rightKeys = Set(right.keys)
        for key in rightKeys.subtracting(leftKeys).sorted() {
            rows.append(EntitlementDiffRow(key: key, left: "—", right: valueText(right[key], type: valueType(right[key])), change: .added))
        }
        for key in leftKeys.subtracting(rightKeys).sorted() {
            rows.append(EntitlementDiffRow(key: key, left: valueText(left[key], type: valueType(left[key])), right: "—", change: .removed))
        }
        for key in leftKeys.intersection(rightKeys).sorted() {
            let l = valueText(left[key], type: valueType(left[key]))
            let r = valueText(right[key], type: valueType(right[key]))
            if l != r {
                rows.append(EntitlementDiffRow(key: key, left: l, right: r, change: .changed))
            }
        }
        return rows
    }

    // MARK: URL Scheme

    static func urlSchemes(in object: Any) -> [String] {
        guard let dict = object as? [String: Any],
              let types = dict["CFBundleURLTypes"] as? [[String: Any]] else { return [] }
        var schemes: [String] = []
        for type in types {
            if let list = type["CFBundleURLSchemes"] as? [String] {
                schemes.append(contentsOf: list)
            }
        }
        return schemes
    }

    static func isValidScheme(_ scheme: String) -> Bool {
        let pattern = "^[A-Za-z][A-Za-z0-9+.-]*$"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return false }
        let range = NSRange(scheme.startIndex..<scheme.endIndex, in: scheme)
        return regex.firstMatch(in: scheme, options: [], range: range) != nil
    }

    static func schemeIssues(_ schemes: [String]) -> [String] {
        var issues: [String] = []
        if schemes.isEmpty {
            return ["没有注册 URL Scheme：外部无法通过链接唤起这个 App。"]
        }
        let systemReserved = ["http", "https", "file", "mailto", "tel", "sms", "itms-apps", "itms-services"]
        for scheme in schemes {
            if !isValidScheme(scheme) {
                issues.append("「\(scheme)」不是合法 Scheme：只能包含字母、数字、+、-、.，且必须以字母开头。")
            }
            if systemReserved.contains(scheme.lowercased()) {
                issues.append("「\(scheme)」是系统保留 Scheme，注册了也不会被系统优先交给你。")
            }
        }
        let duplicated = Dictionary(grouping: schemes, by: { $0.lowercased() }).filter { $0.value.count > 1 }.keys
        for key in duplicated {
            issues.append("「\(key)」重复注册了多次。")
        }
        return issues
    }

    // MARK: 批量替换

    static func replace(in object: Any, find: String, replacement: String) -> (object: Any, count: Int) {
        guard !find.isEmpty else { return (object, 0) }
        var count = 0
        func walk(_ value: Any) -> Any {
            if let string = value as? String {
                if string.contains(find) {
                    count += string.components(separatedBy: find).count - 1
                    return string.replacingOccurrences(of: find, with: replacement)
                }
                return string
            }
            if let dict = value as? [String: Any] {
                var result: [String: Any] = [:]
                for (key, item) in dict {
                    var newKey = key
                    if key.contains(find) {
                        count += key.components(separatedBy: find).count - 1
                        newKey = key.replacingOccurrences(of: find, with: replacement)
                    }
                    result[newKey] = walk(item)
                }
                return result
            }
            if let array = value as? [Any] {
                return array.map { walk($0) }
            }
            return value
        }
        let updated = walk(object)
        return (updated, count)
    }

    // MARK: 总览

    static func overviewRows(for object: Any) -> [(String, String)] {
        guard let dict = object as? [String: Any] else {
            if let array = object as? [Any] {
                return [("顶层类型", "数组"), ("元素个数", "\(array.count)"), ("可转换", "JSON / plist")]
            }
            return [("顶层类型", "标量")]
        }
        let keys = dict.keys.sorted()
        var rows: [(String, String)] = [("顶层类型", "字典"), ("键数量", "\(keys.count)")]
        for key in keys.prefix(3) {
            rows.append((key, valueText(dict[key], type: valueType(dict[key]))))
        }
        return rows
    }
}
