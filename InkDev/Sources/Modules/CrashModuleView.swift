import SwiftUI

// MARK: - 视图模型

final class CrashViewModel: ObservableObject {
    @Published var report: CrashReport?
    @Published var errorMessage: String?
    @Published var isBusy = false

    func load(url: URL) {
        isBusy = true
        errorMessage = nil
        DispatchQueue.global(qos: .userInitiated).async {
            let data = FileStore.data(url)
            let text = data.flatMap { data -> String? in
                if let utf8 = String(data: data, encoding: .utf8) { return utf8 }
                return String(data: data, encoding: .isoLatin1)
            }
            var parsed: CrashReport? = nil
            if let text = text {
                parsed = CrashLogParser.parse(text: text, fileName: url.lastPathComponent, fileSize: data?.count ?? 0)
            }
            DispatchQueue.main.async {
                self.isBusy = false
                if let parsed = parsed {
                    self.report = parsed
                } else {
                    self.report = nil
                    self.errorMessage = "解析失败：这不像 .ips / .crash。确认文件没有被截断，且第一段是 JSON 或包含 Exception Type。"
                }
            }
        }
    }

    func loadSample() {
        guard let text = SampleLibrary.crashText() else {
            errorMessage = "内置示例缺失。"
            return
        }
        isBusy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let parsed = CrashLogParser.parse(text: text, fileName: "sample-crash.ips", fileSize: text.utf8.count)
            DispatchQueue.main.async {
                self.isBusy = false
                if let parsed = parsed {
                    self.report = parsed
                } else {
                    self.errorMessage = "示例解析失败，请反馈。"
                }
            }
        }
    }

    func clear() {
        report = nil
        errorMessage = nil
    }
}

// MARK: - 主页面

struct CrashModuleView: View {
    @StateObject private var model = CrashViewModel()

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 14) {
                InkPageHeader(title: "崩溃离线诊断",
                              subtitle: "导入 .ips / .crash，用人话告诉你：哪句话崩的、为什么、下一步查什么",
                              seal: "诊")
                StepGuideView(steps: [
                    "iPhone「设置 → 隐私与安全性 → 分析与改进 → 分析数据」，找到以 App 名开头的 .ips。",
                    "点开右上角分享 → 存储到「文件」，或直接隔空投送到本机。",
                    "回到这里导入，先看「异常判读」，再看崩溃线程最上面 3 帧。"
                ], footNote: "新版系统把崩溃报告叫「分析数据」，旧版在「隐私 → 分析与改进 → 分析数据」；没有条目说明 App 没崩过或共享分析被关闭。")

                HStack(spacing: 8) {
                    SampleButton(title: "加载示例崩溃", subtitle: "EXC_BAD_ACCESS · 真实结构") {
                        model.loadSample()
                    }
                    Spacer(minLength: 0)
                    FileImportButton(kind: .crash, label: "导入日志") { url in
                        model.load(url: url)
                    }
                }

                if model.isBusy {
                    HStack(spacing: 8) {
                        ProgressView().tint(InkColor.cinnabar)
                        Text("正在解析崩溃日志…").font(InkFont.body(11.5)).foregroundColor(InkColor.inkSoft)
                        Spacer(minLength: 0)
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 10).fill(InkColor.paperRaised))
                }

                if let error = model.errorMessage {
                    InkNotice(level: .danger, text: error)
                }

                if let report = model.report {
                    reportBody(report)
                } else if !model.isBusy {
                    intro
                }

                GlossaryLink(detail: "EXC_BAD_ACCESS、Jetsam、0x8badf00d、dSYM…")
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 26)
        }
        .onAppear { consumeExternalImport() }
        .onReceive(InkImportRouter.shared.$pending) { _ in consumeExternalImport() }
    }

    /// 从外部打开的 .ips / .crash
    private func consumeExternalImport() {
        guard let request = InkImportRouter.shared.pending, request.kind == .crash else { return }
        InkImportRouter.shared.consume(request)
        model.load(url: request.url)
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 10) {
            InkSectionTitle(title: "崩溃报告长什么样", hint: "两段 JSON")
            Text("第一段是一行摘要：App 名、系统版本、发生时间、设备代号。第二段才是正文：异常类型、崩溃线程、调用栈、加载镜像。")
                .font(InkFont.body(11.5))
                .foregroundColor(InkColor.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
            Text("把崩溃线程最上面的三帧按顺序读：第一帧通常是出错函数，第二帧是它的调用者，第三帧再往上。")
                .font(InkFont.body(11.5))
                .foregroundColor(InkColor.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                TermChipKey(key: "ips")
                TermChipKey(key: "crash-log")
                Spacer(minLength: 0)
            }
        }
        .inkCard()
    }

    // MARK: 报告

    @ViewBuilder
    private func reportBody(_ report: CrashReport) -> some View {
        CrashHeadlineCard(report: report)
        CrashDiagnosisCard(report: report)
        CrashThreadCard(report: report)

        if report.threads.count > 1 {
            FoldCard(title: "其他线程", subtitle: "\(report.threads.count - 1) 个", initiallyExpanded: false) {
                ForEach(report.threads.indices, id: \.self) { index in
                    let thread = report.threads[index]
                    if !thread.isTriggered {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 5) {
                                Text("线程 \(thread.index)")
                                    .font(InkFont.label(11))
                                    .foregroundColor(InkColor.ink)
                                if !thread.name.isEmpty {
                                    Text(thread.name)
                                        .font(InkFont.mono(9))
                                        .foregroundColor(InkColor.inkFaint)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 0)
                                Text("\(thread.frames.count) 帧")
                                    .font(InkFont.body(9))
                                    .foregroundColor(InkColor.inkFaint)
                            }
                            ForEach(thread.frames.prefix(3).indices, id: \.self) { frameIndex in
                                let frame = thread.frames[frameIndex]
                                Text("  \(frame.imageName) · \(frame.symbol)")
                                    .font(InkFont.mono(8.8))
                                    .foregroundColor(InkColor.inkFaint)
                                    .lineLimit(1)
                            }
                        }
                        .padding(.vertical, 4)
                        InkDivider()
                    }
                }
            }
        }

        FoldCard(title: "加载镜像", subtitle: "\(report.images.count) 个", initiallyExpanded: false) {
            ForEach(report.images.indices, id: \.self) { index in
                let image = report.images[index]
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(image.name)
                            .font(InkFont.label(10.5))
                            .foregroundColor(InkColor.ink)
                        Text(image.arch)
                            .font(InkFont.body(8.5))
                            .foregroundColor(InkColor.inkFaint)
                        Spacer(minLength: 0)
                        Text(image.base)
                            .font(InkFont.mono(8.5))
                            .foregroundColor(InkColor.inkFaint)
                    }
                    Text(image.path)
                        .font(InkFont.mono(8))
                        .foregroundColor(InkColor.inkFaint)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .padding(.vertical, 3)
            }
        }

        FoldCard(title: "原始日志", subtitle: "\(Humanize.byteString(UInt64(report.fileSize)))", initiallyExpanded: false) {
            InkCodeBlock(text: String(report.rawText.prefix(20000)), maxHeight: 300)
            HStack {
                InkTapButton(title: "导出整理后的报告", icon: "square.and.arrow.up") {
                    _ = FileStore.writeExport(name: "崩溃诊断.md", text: makeSummary(report))
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func makeSummary(_ report: CrashReport) -> String {
        var lines: [String] = []
        lines.append("# 崩溃诊断 · \(report.appName)")
        lines.append("")
        lines.append("- 文件：\(report.fileName)（\(report.format)）")
        lines.append("- 版本：\(report.appVersion) (\(report.buildVersion))")
        lines.append("- 系统：\(report.osVersion) · 机型 \(report.deviceModel)")
        lines.append("- 时间：\(report.capturedAt)")
        lines.append("- 异常：\(report.exceptionType) \(report.exceptionSubtype)")
        lines.append("- 信号：\(report.signal) · 终止：\(report.termination)")
        lines.append("")
        lines.append("## 判读")
        for item in report.diagnosis { lines.append("- " + item) }
        if let thread = report.triggeredThread {
            lines.append("")
            lines.append("## 崩溃线程 \(thread.index) 的前 10 帧")
            for frame in thread.frames.prefix(10) {
                lines.append("\(frame.index). \(frame.imageName) · \(frame.symbol) \(frame.file.isEmpty ? "" : frame.file + ":" + String(frame.line ?? 0))")
            }
        }
        return lines.joined(separator: "\n")
    }
}

// MARK: - 报告头

struct CrashHeadlineCard: View {
    let report: CrashReport

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 9) {
                SealStamp(text: "崩", size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(report.appName)
                        .font(InkFont.heading(17))
                        .foregroundColor(InkColor.ink)
                    Text(report.exceptionType + (report.exceptionSubtype == "—" ? "" : " · " + report.exceptionSubtype))
                        .font(InkFont.mono(10))
                        .foregroundColor(InkColor.cinnabar)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }

            if let term = TermLibrary.crashTerm(for: report.exceptionType) {
                TermInline(term: term)
            }

            InkDivider()

            KeyValueGrid(rows: [
                ("格式", report.format),
                ("Bundle", report.bundleID),
                ("版本", "\(report.appVersion) (\(report.buildVersion))"),
                ("系统", report.osVersion),
                ("机型代号", report.deviceModel),
                ("发生时间", report.capturedAt),
                ("启动时间", report.launchedAt),
                ("运行时长", report.uptime),
                ("终止原因", report.termination),
                ("异常代码", report.exceptionCodes)
            ])

            if report.signal != "—" {
                HStack(spacing: 6) {
                    Text("信号")
                        .font(InkFont.body(10.5))
                        .foregroundColor(InkColor.inkFaint)
                    Text(report.signal)
                        .font(InkFont.mono(10))
                        .foregroundColor(InkColor.inkSoft)
                    Spacer(minLength: 0)
                }
            }
        }
        .inkCard()
    }
}

// MARK: - 判读

struct CrashDiagnosisCard: View {
    let report: CrashReport

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                Image(systemName: "stethoscope")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(InkColor.cinnabar)
                Text("人话判读")
                    .font(InkFont.heading(14.5))
                    .foregroundColor(InkColor.ink)
                Spacer(minLength: 0)
            }
            ForEach(report.diagnosis.indices, id: \.self) { index in
                HStack(alignment: .top, spacing: 8) {
                    Text("\(index + 1)")
                        .font(InkFont.label(9.5))
                        .foregroundColor(InkColor.paper)
                        .frame(width: 16, height: 16)
                        .background(Circle().fill(InkColor.cinnabar.opacity(0.8)))
                    Text(report.diagnosis[index])
                        .font(InkFont.body(11.8))
                        .foregroundColor(InkColor.inkSoft)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(InkColor.cinnabar.opacity(0.045))
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .stroke(InkColor.cinnabar.opacity(0.22), lineWidth: 0.8))
        )
    }
}

// MARK: - 崩溃线程

struct CrashThreadCard: View {
    let report: CrashReport

    var body: some View {
        FoldCard(title: "崩溃线程调用栈", subtitle: "最上面一帧通常就是出错位置") {
            if let thread = report.triggeredThread {
                HStack(spacing: 6) {
                    InkBadge(text: "线程 \(thread.index)")
                    if !thread.name.isEmpty {
                        Text(thread.name)
                            .font(InkFont.mono(9.5))
                            .foregroundColor(InkColor.inkFaint)
                    }
                    Spacer(minLength: 0)
                    Text("\(thread.frames.count) 帧")
                        .font(InkFont.body(9.5))
                        .foregroundColor(InkColor.inkFaint)
                }
                if thread.frames.isEmpty {
                    InkNotice(level: .warning, text: "这个线程没有帧信息，日志可能被裁切。")
                }
                ForEach(thread.frames.prefix(14).indices, id: \.self) { index in
                    let frame = thread.frames[index]
                    let linePart = frame.line.map { ":" + String($0) } ?? ""
                    HStack(alignment: .top, spacing: 7) {
                        Text("\(frame.index)")
                            .font(InkFont.mono(9))
                            .foregroundColor(InkColor.inkFaint)
                            .frame(width: 20, alignment: .trailing)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(frame.symbol)
                                .font(InkFont.mono(9.8))
                                .foregroundColor(index == 0 ? InkColor.cinnabar : InkColor.inkSoft)
                                .fixedSize(horizontal: false, vertical: true)
                            HStack(spacing: 4) {
                                Text(frame.imageName)
                                    .font(InkFont.body(8.8))
                                    .foregroundColor(InkColor.inkFaint)
                                if !frame.file.isEmpty {
                                    Text("· " + frame.file + linePart)
                                        .font(InkFont.mono(8.5))
                                        .foregroundColor(InkColor.inkFaint)
                                        .lineLimit(1)
                                }
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 3)
                    if index < min(13, thread.frames.count - 1) {
                        Rectangle().fill(InkColor.lineFaint.opacity(0.4)).frame(height: 0.5)
                    }
                }
                if thread.frames.count > 14 {
                    Text("还有 \(thread.frames.count - 14) 帧，点开「原始日志」看完整内容。")
                        .font(InkFont.body(9.5))
                        .foregroundColor(InkColor.inkFaint)
                        .padding(.top, 3)
                }
            } else {
                Text("没有识别到崩溃线程。")
                    .font(InkFont.body(11))
                    .foregroundColor(InkColor.inkFaint)
            }
        }
    }
}
