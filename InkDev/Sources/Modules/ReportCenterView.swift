import SwiftUI

// MARK: - 简易 Markdown 显示

struct MarkdownView: View {
    let markdown: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(lines.indices, id: \.self) { index in
                lineView(lines[index])
            }
        }
    }

    private var lines: [String] {
        markdown.components(separatedBy: "\n")
    }

    @ViewBuilder
    private func lineView(_ raw: String) -> some View {
        let line = raw
        if line.trimmingCharacters(in: .whitespaces).isEmpty {
            Spacer().frame(height: 2)
        } else if line.hasPrefix("### ") {
            Text(String(line.dropFirst(4)))
                .font(InkFont.heading(13))
                .foregroundColor(InkColor.cinnabar)
                .padding(.top, 4)
        } else if line.hasPrefix("## ") {
            Text(String(line.dropFirst(3)))
                .font(InkFont.heading(15.5))
                .foregroundColor(InkColor.ink)
                .padding(.top, 8)
        } else if line.hasPrefix("# ") {
            Text(String(line.dropFirst(2)))
                .font(InkFont.title(19))
                .foregroundColor(InkColor.ink)
        } else if line.hasPrefix("- ") || line.hasPrefix("  - ") {
            HStack(alignment: .top, spacing: 5) {
                Text("•")
                    .font(InkFont.body(11))
                    .foregroundColor(InkColor.cinnabar)
                Text(line.hasPrefix("  - ") ? String(line.dropFirst(4)) : String(line.dropFirst(2)))
                    .font(InkFont.body(10.8))
                    .foregroundColor(InkColor.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, line.hasPrefix("  - ") ? 12 : 2)
        } else if line.hasPrefix("> ") {
            Text(String(line.dropFirst(2)))
                .font(InkFont.body(10.5))
                .foregroundColor(InkColor.inkFaint)
                .italic()
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 7).fill(InkColor.gold.opacity(0.06)))
        } else if line == "---" {
            InkDivider()
        } else {
            Text(line)
                .font(InkFont.body(10.8))
                .foregroundColor(InkColor.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
    }
}

// MARK: - 报告中心

struct ReportCenterView: View {
    @State private var reports: [InkReport] = ReportCenter.all()
    @State private var filter: ReportKind? = nil
    @State private var selected: InkReport?
    @State private var showClearConfirm = false

    private var filtered: [InkReport] {
        guard let filter = filter else { return reports }
        return reports.filter { $0.kind == filter }
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 14) {
                FeatureHeader(seal: "报",
                              title: "综合检测报告中心",
                              subtitle: "把 IPA 安全、DEB 安检、签名、崩溃报告归档在本机，一键导出 HTML / JSON / PDF",
                              badge: "本机归档")
                StepGuideView(title: "报告怎么来", steps: [
                    "在各模块的扫描 / 诊断结果页点「归档到报告中心」。",
                    "这里按类型筛选、预览，再导出 HTML / JSON / PDF。",
                    "报告只存在本机 Documents/墨匠报告，不会上传。"
                ])

                if !reports.isEmpty {
                    filterBar
                    summaryCard
                }

                if filtered.isEmpty {
                    InkEmptyState(icon: "tray", title: "还没有报告",
                                  message: "去「透视 → 安全扫描」或「安检」扫一个包，然后在结果页点归档。")
                } else {
                    ForEach(filtered) { report in
                        Button {
                            selected = report
                        } label: {
                            reportRow(report)
                        }
                        .buttonStyle(.plain)
                    }
                }

                if !reports.isEmpty {
                    HStack {
                        InkTapButton(title: "清空全部", icon: "trash") { showClearConfirm = true }
                        Spacer(minLength: 0)
                        Text("共 \(reports.count) 份")
                            .font(InkFont.body(9))
                            .foregroundColor(InkColor.inkFaint)
                    }
                    .padding(.top, 4)
                }

                GlossaryLink(detail: "HTML / JSON / PDF 导出、报告归档…点开看")
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 26)
        }
        .onAppear { reports = ReportCenter.all() }
        .sheet(item: $selected) { report in
            ReportDetailView(report: report, onDelete: {
                ReportCenter.delete(id: report.id)
                reports = ReportCenter.all()
                selected = nil
            })
        }
        .alert("清空全部报告？", isPresented: $showClearConfirm) {
            Button("清空", role: .destructive) {
                ReportCenter.clearAll()
                reports = []
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("只会删除墨匠报告目录里的归档，不影响你的其它文件。")
        }
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                chip(title: "全部", active: filter == nil) { filter = nil }
                ForEach(ReportKind.allCases) { kind in
                    if reports.contains(where: { $0.kind == kind }) {
                        chip(title: kind.rawValue, active: filter == kind) { filter = kind }
                    }
                }
            }
        }
    }

    private func chip(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(InkFont.label(10.5))
                .foregroundColor(active ? InkColor.paper : InkColor.inkSoft)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    Capsule().fill(active ? InkColor.cinnabar : InkColor.paperRaised)
                        .overlay(Capsule().stroke(active ? Color.clear : InkColor.line, lineWidth: 0.7))
                )
        }
        .buttonStyle(.plain)
    }

    private var summaryCard: some View {
        FactStrip(items: [
            ("报告总数", "\(reports.count)"),
            ("安全", "\(reports.filter { $0.kind == .security }.count)"),
            ("崩溃", "\(reports.filter { $0.kind == .crash }.count)")
        ])
    }

    private func reportRow(_ report: InkReport) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: report.kind.icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(InkColor.cinnabar)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(report.title)
                        .font(InkFont.label(12))
                        .foregroundColor(InkColor.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Text(report.shortDate)
                        .font(InkFont.body(8.8))
                        .foregroundColor(InkColor.inkFaint)
                }
                Text(report.summary)
                    .font(InkFont.body(9.5))
                    .foregroundColor(InkColor.inkFaint)
                    .lineLimit(2)
                HStack(spacing: 5) {
                    RiskPill(text: report.kind.rawValue, color: InkColor.gold)
                    if !report.sourceName.isEmpty {
                        Text(report.sourceName)
                            .font(InkFont.mono(8))
                            .foregroundColor(InkColor.inkFaint)
                            .lineLimit(1)
                    }
                }
            }
        }
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 11).fill(InkColor.paperRaised)
            .overlay(RoundedRectangle(cornerRadius: 11).stroke(InkColor.lineFaint, lineWidth: 0.8)))
    }
}

// MARK: - 报告详情

struct ReportDetailView: View {
    let report: InkReport
    let onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var exportedMessage: String?
    @State private var showDeleteConfirm = false
    @State private var shareURL: URL?

    private struct SharePayload: Identifiable {
        let id = UUID()
        let url: URL
    }

    var body: some View {
        NavigationStack {
            ZStack {
                PaperBackground()
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 9) {
                            SealStamp(text: String(report.kind.rawValue.prefix(1)), size: 34)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(report.title)
                                    .font(InkFont.heading(16))
                                    .foregroundColor(InkColor.ink)
                                Text(Humanize.date(report.createdAt))
                                    .font(InkFont.body(9.5))
                                    .foregroundColor(InkColor.inkFaint)
                            }
                            Spacer(minLength: 0)
                        }
                        MarkdownView(markdown: report.markdown)
                        if let message = exportedMessage {
                            InkNotice(level: .success, text: message)
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle("报告")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("关闭") { dismiss() }
                        .foregroundColor(InkColor.cinnabar)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button("导出 PDF") { exportPDF() }
                        Button("导出 HTML") { exportHTML() }
                        Button("导出 JSON") { exportJSON() }
                        Button("导出 Markdown") { exportMarkdown() }
                        Divider()
                        Button("删除报告", role: .destructive) { showDeleteConfirm = true }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .foregroundColor(InkColor.cinnabar)
                    }
                }
            }
            .alert("删除这份报告？", isPresented: $showDeleteConfirm) {
                Button("删除", role: .destructive) { onDelete() }
                Button("取消", role: .cancel) {}
            }
            .sheet(item: Binding(
                get: { shareURL.map { SharePayload(url: $0) } },
                set: { if $0 == nil { shareURL = nil } }
            )) { payload in
                ActivityView(items: [payload.url])
            }
        }
    }

    private func exportPDF() {
        if let url = ReportPDF.export(report) {
            exportedMessage = "已生成 PDF：\(url.lastPathComponent)"
            shareURL = url
        } else {
            exportedMessage = "PDF 生成失败。"
        }
    }

    private func exportHTML() {
        if let url = ReportCenter.exportHTML(report) {
            exportedMessage = "已导出 HTML：\(url.lastPathComponent)"
            shareURL = url
        }
    }

    private func exportJSON() {
        if let url = ReportCenter.exportJSON(report) {
            exportedMessage = "已导出 JSON：\(url.lastPathComponent)"
            shareURL = url
        }
    }

    private func exportMarkdown() {
        if let url = ReportCenter.exportMarkdown(report) {
            exportedMessage = "已导出 Markdown：\(url.lastPathComponent)"
            shareURL = url
        }
    }
}
