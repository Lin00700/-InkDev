import Foundation
import UIKit

// MARK: - PDF 导出（UIGraphicsPDFRenderer，A4）

enum ReportPDF {

    struct Style {
        let text: String
        let font: UIFont
        let color: UIColor
        let spacingBefore: CGFloat
        let spacingAfter: CGFloat
        let indent: CGFloat
    }

    static func export(_ report: InkReport) -> URL? {
        let pageRect = CGRect(x: 0, y: 0, width: 595, height: 842)
        let margin: CGFloat = 44
        let contentWidth = pageRect.width - margin * 2
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [
            "Title": report.title,
            "Author": "墨匠 InkDev",
            "Creator": "墨匠 InkDev（本机生成）"
        ]
        let renderer = UIGraphicsPDFRenderer(bounds: pageRect, format: format)

        let data = renderer.pdfData { context in
            var pageNumber = 0
            var y = margin
            func beginPage() {
                context.beginPage()
                pageNumber += 1
            }
            func drawFooter() {
                let footer = "墨匠 InkDev · \(report.title) · 第 \(pageNumber) 页"
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 8),
                    .foregroundColor: UIColor(white: 0.45, alpha: 1)
                ]
                let size = (footer as NSString).size(withAttributes: attributes)
                (footer as NSString).draw(at: CGPoint(x: (pageRect.width - size.width) / 2,
                                                      y: pageRect.height - 26),
                                          withAttributes: attributes)
            }

            context.beginPage()
            // 标题区
            let titleAttributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 22),
                .foregroundColor: UIColor(red: 0.11, green: 0.10, blue: 0.09, alpha: 1)
            ]
            let subtitleAttributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 9.5),
                .foregroundColor: UIColor(red: 0.42, green: 0.40, blue: 0.36, alpha: 1)
            ]
            let title = report.title
            let titleHeight = (title as NSString).boundingRect(with: CGSize(width: contentWidth, height: 200),
                                                               options: [.usesLineFragmentOrigin],
                                                               attributes: titleAttributes,
                                                               context: nil).height
            (title as NSString).draw(in: CGRect(x: margin, y: y, width: contentWidth, height: titleHeight),
                                     withAttributes: titleAttributes)
            y += titleHeight + 6
            let subtitle = "\(report.kind.rawValue) · \(Humanize.date(report.createdAt)) · 由 墨匠 InkDev 在本机生成"
            let subtitleHeight = (subtitle as NSString).boundingRect(with: CGSize(width: contentWidth, height: 40),
                                                                     options: [.usesLineFragmentOrigin],
                                                                     attributes: subtitleAttributes,
                                                                     context: nil).height
            (subtitle as NSString).draw(in: CGRect(x: margin, y: y, width: contentWidth, height: subtitleHeight),
                                        withAttributes: subtitleAttributes)
            y += subtitleHeight + 10
            UIColor(red: 0.72, green: 0.20, blue: 0.16, alpha: 1).setFill()
            UIBezierPath(rect: CGRect(x: margin, y: y, width: 64, height: 2.5)).fill()
            y += 18

            let styles = parse(report.markdown)
            for style in styles {
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: style.font,
                    .foregroundColor: style.color
                ]
                let availableWidth = contentWidth - style.indent
                let height = (style.text as NSString).boundingRect(with: CGSize(width: availableWidth, height: 4000),
                                                                   options: [.usesLineFragmentOrigin, .usesFontLeading],
                                                                   attributes: attributes,
                                                                   context: nil).height
                let needed = style.spacingBefore + height + style.spacingAfter
                if y + needed > pageRect.height - margin - 18 {
                    drawFooter()
                    beginPage()
                    y = margin
                }
                y += style.spacingBefore
                (style.text as NSString).draw(in: CGRect(x: margin + style.indent, y: y,
                                                         width: availableWidth, height: height + 1),
                                              withAttributes: attributes)
                y += height + style.spacingAfter
            }
            drawFooter()
        }

        let base = safeName(report.title)
        return FileStore.writeExport(name: base + ".pdf", data: data)
    }

    // MARK: 极简 Markdown 样式

    private static func parse(_ markdown: String) -> [Style] {
        var styles: [Style] = []
        let ink = UIColor(red: 0.11, green: 0.10, blue: 0.09, alpha: 1)
        let soft = UIColor(red: 0.27, green: 0.26, blue: 0.23, alpha: 1)
        let cinnabar = UIColor(red: 0.62, green: 0.19, blue: 0.15, alpha: 1)
        let faint = UIColor(red: 0.48, green: 0.45, blue: 0.40, alpha: 1)
        for rawLine in markdown.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                styles.append(Style(text: " ", font: UIFont.systemFont(ofSize: 4), color: .clear,
                                    spacingBefore: 0, spacingAfter: 4, indent: 0))
                continue
            }
            if line.hasPrefix("### ") {
                styles.append(Style(text: clean(String(line.dropFirst(4))),
                                    font: UIFont.boldSystemFont(ofSize: 12.5), color: cinnabar,
                                    spacingBefore: 8, spacingAfter: 3, indent: 0))
            } else if line.hasPrefix("## ") {
                styles.append(Style(text: clean(String(line.dropFirst(3))),
                                    font: UIFont.boldSystemFont(ofSize: 15), color: ink,
                                    spacingBefore: 14, spacingAfter: 5, indent: 0))
            } else if line.hasPrefix("# ") {
                styles.append(Style(text: clean(String(line.dropFirst(2))),
                                    font: UIFont.boldSystemFont(ofSize: 18), color: ink,
                                    spacingBefore: 12, spacingAfter: 6, indent: 0))
            } else if line.hasPrefix("- ") {
                styles.append(Style(text: "• " + clean(String(line.dropFirst(2))),
                                    font: UIFont.systemFont(ofSize: 10), color: soft,
                                    spacingBefore: 1.5, spacingAfter: 1.5, indent: 12))
            } else if line.hasPrefix("  - ") {
                styles.append(Style(text: "– " + clean(String(line.dropFirst(4))),
                                    font: UIFont.systemFont(ofSize: 9.5), color: faint,
                                    spacingBefore: 1, spacingAfter: 1, indent: 26))
            } else if line.hasPrefix("> ") {
                styles.append(Style(text: clean(String(line.dropFirst(2))),
                                    font: UIFont.italicSystemFont(ofSize: 10), color: faint,
                                    spacingBefore: 4, spacingAfter: 4, indent: 8))
            } else if line == "---" {
                styles.append(Style(text: " ", font: UIFont.systemFont(ofSize: 2), color: .clear,
                                    spacingBefore: 0, spacingAfter: 8, indent: 0))
            } else {
                styles.append(Style(text: clean(line), font: UIFont.systemFont(ofSize: 10.5),
                                    color: soft, spacingBefore: 2, spacingAfter: 2, indent: 0))
            }
        }
        return styles
    }

    private static func clean(_ text: String) -> String {
        return text
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "`", with: "")
    }

    private static func safeName(_ title: String) -> String {
        let invalid = CharacterSet(charactersIn: "/\\:*?\"<>|")
        var name = title.components(separatedBy: invalid).joined(separator: "-")
        name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { name = "墨匠报告" }
        if name.count > 50 { name = String(name.prefix(50)) }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmm"
        return name + "-" + formatter.string(from: Date())
    }
}
