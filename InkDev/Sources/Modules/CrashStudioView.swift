import SwiftUI

// MARK: - 批量崩溃条目

struct CrashEntry: Identifiable {
    let id: UUID
    let url: URL
    let report: CrashReport
    let addedAt: Date
}

// MARK: - 视图模型

final class CrashStudioModel: ObservableObject {
    @Published var entries: [CrashEntry] = []
    @Published var selectedID: UUID?
    @Published var isBusy = false
    @Published var statusText = ""
    @Published var errorMessage: String?
    @Published var dsym: DSYMStore?
    @Published var symbolicated: SymbolicatedCrash?
    @Published var dsymError: String?

    var selectedEntry: CrashEntry? {
        if let id = selectedID, let entry = entries.first(where: { $0.id == id }) { return entry }
        return entries.first
    }

    var report: CrashReport? { selectedEntry?.report }

    // MARK: 导入

    func load(url: URL) {
        load(urls: [url])
    }

    func load(urls: [URL]) {
        guard !urls.isEmpty else { return }
        isBusy = true
        errorMessage = nil
        statusText = "正在解析 \(urls.count) 份崩溃日志…"
        DispatchQueue.global(qos: .userInitiated).async {
            var newEntries: [CrashEntry] = []
            var failures: [String] = []
            for url in urls {
                let data = FileStore.data(url)
                let text = data.flatMap { data -> String? in
                    if let utf8 = String(data: data, encoding: .utf8) { return utf8 }
                    return String(data: data, encoding: .isoLatin1)
                }
                if let text = text,
                   let report = CrashLogParser.parse(text: text, fileName: url.lastPathComponent, fileSize: data?.count ?? 0) {
                    newEntries.append(CrashEntry(id: UUID(), url: url, report: report, addedAt: Date()))
                } else {
                    failures.append(url.lastPathComponent)
                }
            }
            DispatchQueue.main.async {
                self.isBusy = false
                self.statusText = ""
                self.entries.append(contentsOf: newEntries)
                if self.selectedID == nil { self.selectedID = newEntries.first?.id }
                if !failures.isEmpty {
                    self.errorMessage = "这些文件不像 .ips / .crash：" + failures.joined(separator: "、")
                }
                self.resymbolicate()
            }
        }
    }

    func loadSample() {
        let urls = SampleLibrary.crashBatch
        if urls.isEmpty {
            if let url = SampleLibrary.crash { load(url: url) } else { errorMessage = "内置示例缺失。" }
            return
        }
        load(urls: urls)
    }

    func select(_ entry: CrashEntry) {
        selectedID = entry.id
        resymbolicate()
    }

    func remove(_ entry: CrashEntry) {
        entries.removeAll { $0.id == entry.id }
        if selectedID == entry.id { selectedID = entries.first?.id }
        resymbolicate()
    }

    func clear() {
        entries = []
        selectedID = nil
        errorMessage = nil
        symbolicated = nil
    }

    // MARK: dSYM

    func loadDSYM(url: URL) {
        isBusy = true
        dsymError = nil
        statusText = "正在读取 dSYM 符号表…"
        DispatchQueue.global(qos: .userInitiated).async {
            let result = CrashSymbolicator.load(url: url)
            DispatchQueue.main.async {
                self.isBusy = false
                self.statusText = ""
                if let store = result.store {
                    self.dsym = store
                    self.dsymError = nil
                    self.resymbolicate()
                } else {
                    self.dsym = nil
                    self.dsymError = result.error ?? "dSYM 解析失败。"
                }
            }
        }
    }

    func loadDSYMSample() {
        guard let url = SampleLibrary.dsym else {
            dsymError = "内置 dSYM 示例缺失。"
            return
        }
        loadDSYM(url: url)
    }

    func removeDSYM() {
        dsym = nil
        symbolicated = nil
        dsymError = nil
    }

    func resymbolicate() {
        guard let store = dsym, let report = report else {
            symbolicated = nil
            return
        }
        symbolicated = CrashSymbolicator.symbolicate(report: report, store: store)
    }

    // MARK: 汇总

    var categoryCounts: [(String, Int)] {
        var counts: [String: Int] = [:]
        for entry in entries {
            let category = CrashTaxonomy.category(for: entry.report)
            counts[category.title, default: 0] += 1
        }
        return counts.sorted { $0.value > $1.value }
    }
}

// MARK: - 页面

struct CrashStudioView: View {
    @ObservedObject var model: CrashStudioModel
    @State private var archived = false

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 14) {
                FeatureHeader(seal: "诊",
                              title: "崩溃智能诊断中心",
                              subtitle: "批量导入 .ips / .crash、按异常分类、浏览完整线程栈、用本地 dSYM 还原符号，再生成中文诊断报告",
                              badge: "批量 + 符号化")
                StepGuideView(title: "从日志到结论", steps: [
                    "一次导入多份崩溃日志；左侧列表会按内存、看门狗、运行时检查等自动分类。",
                    "有 dSYM 就一起导入（Xcode Organizer 导出的 .dSYM.zip 或 DWARF 文件），UUID 对得上才会符号化。",
                    "先看「人话判读」，再看符号化后的崩溃线程前三帧，最后归档、导出或交给 AI。"
                ], footNote: "dSYM 符号化只还原函数名与偏移，不含行号；UUID 不一致时会明确警告，避免给出错位结论。")

                HStack(spacing: 8) {
                    SampleButton(title: "加载示例崩溃", subtitle: "3 份不同异常") {
                        archived = false
                        model.loadSample()
                    }
                    Spacer(minLength: 0)
                    MultiFileImportButton(label: "导入多份日志") { urls in
                        archived = false
                        model.load(urls: urls)
                    }
                }

                HStack(spacing: 8) {
                    FileImportButton(kind: .dsym, label: "导入 dSYM", systemImage: "ladybug", accent: InkColor.gold) { url in
                        model.loadDSYM(url: url)
                    }
                    if model.dsym == nil {
                        Button {
                            model.loadDSYMSample()
                        } label: {
                            Text("用示例 dSYM")
                                .font(InkFont.label(10.5))
                                .foregroundColor(InkColor.gold)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 7)
                                .background(RoundedRectangle(cornerRadius: 8).fill(InkColor.gold.opacity(0.06)))
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer(minLength: 0)
                }

                if model.isBusy {
                    BusyStrip(text: model.statusText)
                }
                if let error = model.errorMessage {
                    InkNotice(level: .danger, text: error)
                }
                if let dsymError = model.dsymError {
                    InkNotice(level: .warning, text: dsymError)
                }
                if let dsym = model.dsym {
                    dsymCard(dsym)
                }

                if model.entries.count > 1 {
                    batchCard
                }

                if let report = model.report {
                    if let symbolicated = model.symbolicated {
                        symbolicationSummary(symbolicated)
                    }
                    CrashHeadlineCard(report: report)
                    CrashDiagnosisCard(report: report)
                    if let symbolicated = model.symbolicated,
                       let thread = symbolicated.threads.first(where: { $0.isTriggered }) ?? symbolicated.threads.first {
                        SymbolicatedThreadCard(thread: thread)
                    } else {
                        CrashThreadCard(report: report)
                    }
                    if model.entries.count > 1 {
                        otherThreadsCard(report)
                    }
                    actionsCard(report)
                } else if !model.isBusy {
                    InkEmptyState(icon: "stethoscope", title: "还没有崩溃日志",
                                  message: "导入 .ips / .crash，或用示例一次体验批量分类与符号化。")
                }

                GlossaryLink(detail: "dSYM、UUID、EXC_BAD_ACCESS、0x8badf00d、Jetson…看人话")
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 26)
        }
    }

    // MARK: dSYM

    private func dsymCard(_ dsym: DSYMStore) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                Image(systemName: "ladybug.fill")
                    .font(.system(size: 13))
                    .foregroundColor(InkColor.gold)
                Text(dsym.fileName)
                    .font(InkFont.label(11.5))
                    .foregroundColor(InkColor.ink)
                    .lineLimit(1)
                Spacer(minLength: 0)
                RiskPill(text: "\(dsym.totalSymbols) 符号", color: InkColor.gold)
                Button {
                    model.removeDSYM()
                } label: {
                    Image(systemName: "xmark.circle")
                        .font(.system(size: 12))
                        .foregroundColor(InkColor.inkFaint)
                }
                .buttonStyle(.plain)
            }
            ForEach(dsym.images.indices, id: \.self) { index in
                let image = dsym.images[index]
                Text("\(image.name) · \(image.arch) · \(image.uuid)")
                    .font(InkFont.mono(8.5))
                    .foregroundColor(InkColor.inkFaint)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            ForEach(dsym.notes, id: \.self) { note in
                Text("· " + note)
                    .font(InkFont.body(8.8))
                    .foregroundColor(InkColor.inkFaint)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 10).fill(InkColor.gold.opacity(0.05))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(InkColor.gold.opacity(0.25), lineWidth: 0.8)))
    }

    private func symbolicationSummary(_ symbolicated: SymbolicatedCrash) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("符号化结果")
                    .font(InkFont.heading(13.5))
                    .foregroundColor(InkColor.ink)
                Spacer(minLength: 0)
                RiskPill(text: "\(symbolicated.resolvedCount) 帧还原", color: InkColor.jade)
                if symbolicated.unresolvedCount > 0 {
                    RiskPill(text: "\(symbolicated.unresolvedCount) 帧未命中", color: InkColor.ochre)
                }
            }
            ForEach(symbolicated.uuidWarnings, id: \.self) { warning in
                InkNotice(level: .warning, text: warning)
            }
        }
        .inkCard()
    }

    // MARK: 批量列表

    private var batchCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            InkSectionTitle(title: "本次导入", hint: "\(model.entries.count) 份")
            if !model.categoryCounts.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(model.categoryCounts.map { CountItem(name: $0.0, count: $0.1) }) { item in
                            RiskPill(text: "\(item.name) \(item.count)", color: InkColor.cinnabar)
                        }
                    }
                }
            }
            ForEach(model.entries) { entry in
                Button {
                    model.select(entry)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: model.selectedEntry?.id == entry.id ? "largecircle.fill.circle" : "circle")
                            .font(.system(size: 12))
                            .foregroundColor(model.selectedEntry?.id == entry.id ? InkColor.cinnabar : InkColor.inkFaint)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.report.appName + " · " + entry.report.exceptionType)
                                .font(InkFont.label(10.5))
                                .foregroundColor(InkColor.ink)
                                .lineLimit(1)
                            HStack(spacing: 5) {
                                Text(CrashTaxonomy.category(for: entry.report).title)
                                    .font(InkFont.body(8.8))
                                    .foregroundColor(InkColor.cinnabar)
                                Text(entry.url.lastPathComponent)
                                    .font(InkFont.mono(8.2))
                                    .foregroundColor(InkColor.inkFaint)
                                    .lineLimit(1)
                            }
                        }
                        Spacer(minLength: 0)
                        Button {
                            model.remove(entry)
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 9.5))
                                .foregroundColor(InkColor.inkFaint)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
                if entry.id != model.entries.last?.id { InkDivider() }
            }
        }
        .inkCard()
    }

    // MARK: 其他线程 / 动作

    private func otherThreadsCard(_ report: CrashReport) -> some View {
        FoldCard(title: "其他线程", subtitle: "\(max(0, report.threads.count - 1)) 个", initiallyExpanded: false) {
            ForEach(report.threads.indices, id: \.self) { index in
                let thread = report.threads[index]
                if !thread.isTriggered {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("线程 \(thread.index)" + (thread.name.isEmpty ? "" : " · " + thread.name))
                            .font(InkFont.label(9.8))
                            .foregroundColor(InkColor.ink)
                        ForEach(thread.frames.prefix(2).indices, id: \.self) { frameIndex in
                            let frame = thread.frames[frameIndex]
                            Text("  \(frame.imageName) · \(frame.symbol)")
                                .font(InkFont.mono(8.2))
                                .foregroundColor(InkColor.inkFaint)
                                .lineLimit(1)
                        }
                    }
                    .padding(.vertical, 3)
                }
            }
        }
    }

    private func actionsCard(_ report: CrashReport) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                InkTapButton(title: archived ? "已归档" : "归档报告", icon: archived ? "checkmark" : "tray.and.arrow.down", filled: true) {
                    guard !archived else { return }
                    let markdown = model.symbolicated?.markdown ?? makeSummary(report)
                    ReportCenter.save(kind: .crash,
                                      title: "崩溃诊断 · \(report.appName) · \(report.exceptionType)",
                                      summary: CrashTaxonomy.category(for: report).title,
                                      markdown: markdown,
                                      sourceName: report.fileName)
                    archived = true
                }
                InkTapButton(title: "导出 Markdown", icon: "square.and.arrow.up") {
                    _ = FileStore.writeExport(name: "崩溃诊断-\(report.appName).md",
                                              text: model.symbolicated?.markdown ?? makeSummary(report))
                }
                Spacer(minLength: 0)
            }
            Button {
                AIInbox.shared.send(title: "崩溃诊断 · \(report.appName)",
                                    prompt: AIPromptBuilder.crashPrompt(report, symbolicated: model.symbolicated))
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles").font(.system(size: 11, weight: .semibold))
                    Text("交给 AI 进一步诊断").font(InkFont.label(11.5))
                }
                .foregroundColor(InkColor.gold)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(RoundedRectangle(cornerRadius: 9).fill(InkColor.gold.opacity(0.07))
                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(InkColor.gold.opacity(0.30), lineWidth: 0.8)))
            }
            .buttonStyle(.plain)
        }
        .inkCard()
    }

    private func makeSummary(_ report: CrashReport) -> String {
        var lines: [String] = []
        lines.append("# 崩溃诊断 · \(report.appName)")
        lines.append("")
        lines.append("- 文件：\(report.fileName)（\(report.format)）")
        lines.append("- 版本：\(report.appVersion) (\(report.buildVersion))")
        lines.append("- 系统：\(report.osVersion) · 机型 \(report.deviceModel)")
        lines.append("- 异常：\(report.exceptionType) \(report.exceptionSubtype)")
        lines.append("- 信号：\(report.signal) · 终止：\(report.termination)")
        lines.append("")
        lines.append("## 判读")
        for item in report.diagnosis { lines.append("- " + item) }
        if let thread = report.triggeredThread {
            lines.append("")
            lines.append("## 崩溃线程 \(thread.index)")
            for frame in thread.frames.prefix(20) {
                lines.append("\(frame.index). \(frame.imageName) · \(frame.symbol) \(frame.offset)")
            }
        }
        return lines.joined(separator: "\n")
    }
}

// MARK: - 符号化线程卡片

struct SymbolicatedThreadCard: View {
    let thread: SymbolicatedThread

    var body: some View {
        FoldCard(title: "符号化调用栈", subtitle: "线程 \(thread.index) · \(thread.frames.count) 帧") {
            ForEach(thread.frames.prefix(24)) { frame in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .top, spacing: 6) {
                        Text("\(frame.index)")
                            .font(InkFont.mono(8.8))
                            .foregroundColor(InkColor.inkFaint)
                            .frame(width: 20, alignment: .trailing)
                        Text(frame.resolvedSymbol ?? frame.originalSymbol)
                            .font(InkFont.mono(9.3))
                            .foregroundColor(frame.resolvedSymbol == nil ? InkColor.inkFaint : InkColor.ink)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                        Spacer(minLength: 0)
                    }
                    HStack(spacing: 5) {
                        Text(frame.imageName)
                            .font(InkFont.body(8.2))
                            .foregroundColor(InkColor.inkFaint)
                        if !frame.offsetText.isEmpty {
                            Text(frame.offsetText)
                                .font(InkFont.mono(8))
                                .foregroundColor(InkColor.inkFaint)
                        }
                        if !frame.note.isEmpty {
                            Text("· " + frame.note)
                                .font(InkFont.body(8))
                                .foregroundColor(InkColor.ochre)
                                .lineLimit(1)
                        }
                    }
                    .padding(.leading, 26)
                }
                .padding(.vertical, 3)
            }
        }
    }
}

// MARK: - 模块入口

struct CrashModuleView: View {
    @Binding var segment: Int
    @StateObject private var model = CrashStudioModel()

    var body: some View {
        VStack(spacing: 0) {
            InkSegmentBar(titles: ["崩溃解析", "AI 助手"], index: $segment)
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 6)

            Group {
                if segment == 1 {
                    AIAssistantView()
                } else {
                    CrashStudioView(model: model)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onReceive(InkImportRouter.shared.$pending) { request in
            guard let request = request, request.kind == .crash || request.kind == .dsym else { return }
            InkImportRouter.shared.consume(request)
            segment = 0
            if request.kind == .dsym {
                model.loadDSYM(url: request.url)
            } else {
                model.load(url: request.url)
            }
        }
    }
}
