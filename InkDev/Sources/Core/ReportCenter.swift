import Foundation

// MARK: - 报告模型

enum ReportKind: String, Codable, CaseIterable, Identifiable {
    case security = "IPA 安全"
    case deb = "DEB 安检"
    case dylib = "DYLIB 检测"
    case signing = "签名核验"
    case crash = "崩溃诊断"
    case config = "配置分析"
    case file = "文件清单"
    case general = "综合"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .security: return "shield.lefthalf.filled"
        case .deb: return "shippingbox"
        case .dylib: return "puzzlepiece.extension"
        case .signing: return "checkmark.seal"
        case .crash: return "stethoscope"
        case .config: return "doc.text"
        case .file: return "folder"
        case .general: return "doc.richtext"
        }
    }
}

struct InkReport: Identifiable, Codable, Hashable {
    let id: UUID
    let kind: ReportKind
    let title: String
    let sourceName: String
    let createdAt: Date
    let summary: String
    let markdown: String

    var shortDate: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter.string(from: createdAt)
    }
}

// MARK: - 报告中心

enum ReportCenter {
    private static let folderName = "墨匠报告"
    private static let fileName = "reports.json"
    private static let limit = 200

    static var directory: URL {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(folderName, isDirectory: true)
        if !FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
        return url
    }

    private static var storeURL: URL {
        return directory.appendingPathComponent(fileName)
    }

    // MARK: 读写

    static func all() -> [InkReport] {
        guard let data = try? Data(contentsOf: storeURL) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let list = try? decoder.decode([InkReport].self, from: data) else { return [] }
        return list.sorted { $0.createdAt > $1.createdAt }
    }

    @discardableResult
    static func save(kind: ReportKind,
                     title: String,
                     summary: String,
                     markdown: String,
                     sourceName: String = "") -> InkReport {
        let report = InkReport(id: UUID(),
                               kind: kind,
                               title: title,
                               sourceName: sourceName,
                               createdAt: Date(),
                               summary: summary,
                               markdown: markdown)
        var list = all()
        list.insert(report, at: 0)
        if list.count > limit { list = Array(list.prefix(limit)) }
        persist(list)
        return report
    }

    static func delete(id: UUID) {
        var list = all()
        list.removeAll { $0.id == id }
        persist(list)
    }

    static func clearAll() {
        persist([])
    }

    private static func persist(_ list: [InkReport]) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(list) else { return }
        try? data.write(to: storeURL, options: [.atomic])
    }

    // MARK: 导出

    static func exportJSON(_ report: InkReport) -> URL? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(report) else { return nil }
        return FileStore.writeExport(name: safeName(report.title) + ".json", data: data)
    }

    static func exportHTML(_ report: InkReport) -> URL? {
        let html = htmlDocument(title: report.title, markdown: report.markdown)
        return FileStore.writeExport(name: safeName(report.title) + ".html", text: html)
    }

    static func exportMarkdown(_ report: InkReport) -> URL? {
        return FileStore.writeExport(name: safeName(report.title) + ".md", text: report.markdown)
    }

    // MARK: HTML

    static func htmlDocument(title: String, markdown: String) -> String {
        let body = markdownToHTML(markdown)
        return """
        <!DOCTYPE html>
        <html lang="zh-CN">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(escapeHTML(title))</title>
        <style>
        :root { color-scheme: light; }
        body { margin: 0; padding: 28px 20px 60px; background: #f6f2e7; color: #1b1a17;
               font: 16px/1.7 -apple-system, "PingFang SC", "Hiragino Sans GB", sans-serif; }
        main { max-width: 760px; margin: 0 auto; background: #fcf8ee; border: 1px solid #d6cdb8;
               border-radius: 14px; padding: 28px 26px; box-shadow: 0 6px 22px rgba(40,30,10,.10); }
        h1 { font-size: 26px; margin: 0 0 18px; letter-spacing: .5px; }
        h2 { font-size: 19px; margin: 28px 0 10px; padding-left: 10px; border-left: 4px solid #b03a2e; }
        h3 { font-size: 16px; margin: 20px 0 8px; color: #7a2a22; }
        p { margin: 8px 0; }
        ul { padding-left: 22px; }
        li { margin: 4px 0; }
        code { background: #efe8d8; padding: 2px 5px; border-radius: 4px;
               font: 13px/1.5 ui-monospace, "SF Mono", Menlo, monospace; }
        blockquote { margin: 14px 0; padding: 10px 14px; background: #f2ebdb;
                     border-left: 3px solid #c9a961; color: #4a4438; border-radius: 6px; }
        hr { border: none; border-top: 1px dashed #cfc4ab; margin: 22px 0; }
        footer { max-width: 760px; margin: 16px auto 0; text-align: center; color: #8a8170; font-size: 12px; }
        </style>
        </head>
        <body>
        <main>
        \(body)
        </main>
        <footer>由 墨匠 InkDev 在本机生成 · 未上传任何内容</footer>
        </body>
        </html>
        """
    }

    /// 极简 Markdown → HTML：标题、列表、引用、行内代码与粗体。
    static func markdownToHTML(_ markdown: String) -> String {
        var lines: [String] = []
        var inList = false
        func closeList() {
            if inList {
                lines.append("</ul>")
                inList = false
            }
        }
        for rawLine in markdown.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                closeList()
                continue
            }
            if line.hasPrefix("### ") {
                closeList()
                lines.append("<h3>" + inlineHTML(String(line.dropFirst(4))) + "</h3>")
            } else if line.hasPrefix("## ") {
                closeList()
                lines.append("<h2>" + inlineHTML(String(line.dropFirst(3))) + "</h2>")
            } else if line.hasPrefix("# ") {
                closeList()
                lines.append("<h1>" + inlineHTML(String(line.dropFirst(2))) + "</h1>")
            } else if line.hasPrefix("> ") {
                closeList()
                lines.append("<blockquote>" + inlineHTML(String(line.dropFirst(2))) + "</blockquote>")
            } else if line.hasPrefix("- ") || line.hasPrefix("  - ") {
                if !inList {
                    lines.append("<ul>")
                    inList = true
                }
                let content = line.hasPrefix("  - ") ? String(line.dropFirst(4)) : String(line.dropFirst(2))
                lines.append("<li>" + inlineHTML(content) + "</li>")
            } else if line == "---" {
                closeList()
                lines.append("<hr>")
            } else {
                closeList()
                lines.append("<p>" + inlineHTML(line) + "</p>")
            }
        }
        closeList()
        return lines.joined(separator: "\n")
    }

    private static func inlineHTML(_ text: String) -> String {
        var escaped = escapeHTML(text)
        // `code`
        if let regex = try? NSRegularExpression(pattern: "`([^`]+)`") {
            let range = NSRange(escaped.startIndex..<escaped.endIndex, in: escaped)
            escaped = regex.stringByReplacingMatches(in: escaped, options: [], range: range, withTemplate: "<code>$1</code>")
        }
        // **bold**
        if let regex = try? NSRegularExpression(pattern: "\\*\\*([^*]+)\\*\\*") {
            let range = NSRange(escaped.startIndex..<escaped.endIndex, in: escaped)
            escaped = regex.stringByReplacingMatches(in: escaped, options: [], range: range, withTemplate: "<strong>$1</strong>")
        }
        return escaped
    }

    static func escapeHTML(_ text: String) -> String {
        return text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static func safeName(_ title: String) -> String {
        let invalid = CharacterSet(charactersIn: "/\\:*?\"<>|")
        var name = title.components(separatedBy: invalid).joined(separator: "-")
        name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { name = "墨匠报告" }
        if name.count > 60 { name = String(name.prefix(60)) }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmm"
        return name + "-" + formatter.string(from: Date())
    }
}
