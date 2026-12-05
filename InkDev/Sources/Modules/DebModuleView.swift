import SwiftUI

// MARK: - 颜色映射

extension DebRiskLevel {
    var color: Color {
        switch self {
        case .green: return InkColor.jade
        case .yellow: return InkColor.ochre
        case .red: return InkColor.cinnabar
        }
    }

    var softColor: Color {
        switch self {
        case .green: return InkColor.jade.opacity(0.09)
        case .yellow: return InkColor.ochre.opacity(0.10)
        case .red: return InkColor.cinnabar.opacity(0.09)
        }
    }

    var icon: String {
        switch self {
        case .green: return "checkmark.shield"
        case .yellow: return "exclamationmark.triangle"
        case .red: return "xmark.octagon"
        }
    }
}

// MARK: - 视图模型

final class DebViewModel: ObservableObject {
    @Published var result: DebScanResult?
    @Published var errorMessage: String?
    @Published var isBusy = false
    @Published var statusText = ""

    func load(url: URL) {
        isBusy = true
        errorMessage = nil
        statusText = "正在解开 ar / tar 归档并逐条扫描，稍等一两秒…"
        DispatchQueue.global(qos: .userInitiated).async {
            let scan = DebScanner.scan(url: url)
            DispatchQueue.main.async {
                self.isBusy = false
                self.statusText = ""
                if let result = scan.result {
                    self.result = result
                } else {
                    self.result = nil
                    self.errorMessage = scan.error ?? "解析失败，未知原因。"
                }
            }
        }
    }

    func loadSample() {
        guard let url = SampleLibrary.deb else {
            errorMessage = "内置示例缺失，请重新安装 App。"
            return
        }
        load(url: url)
    }

    func clear() {
        result = nil
        errorMessage = nil
        statusText = ""
    }
}

// MARK: - 主页面

struct DebScanView: View {
    @StateObject private var model = DebViewModel()
    @State private var showAllFindings = false
    @State private var sensitiveOnly = false

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 14) {
                InkPageHeader(title: "插件安检 · .deb",
                              subtitle: "拆开越狱插件安装包：装什么、跑什么脚本、注入谁、往哪打电话",
                              seal: "检")
                StepGuideView(steps: [
                    "找到插件的 .deb：Sileo / Zebra 的下载缓存，或 Filza 里 \"/var/mobile/Media/…\" 下的安装包。",
                    "点「选择 .deb 文件」或「加载示例 .deb」，全部在本机解包，不上传、不联网。",
                    "先看顶部红 / 黄 / 绿，再展开「安装脚本」「注入范围」「动态库」核对证据。"
                ], footNote: "提示：红色不等于病毒。正版插件也可能用 curl 更新、注入 SpringBoard；它只是把「值得你停下来想一想」的地方摆出来。")

                HStack(spacing: 8) {
                    SampleButton(title: "加载示例 .deb", subtitle: "含高危 postinst、SpringBoard 与银行注入") {
                        model.loadSample()
                    }
                    Spacer(minLength: 0)
                    FileImportButton(kind: .deb, label: "选择 .deb 文件") { url in
                        model.load(url: url)
                    }
                }

                if model.isBusy {
                    HStack(spacing: 8) {
                        ProgressView().tint(InkColor.cinnabar)
                        Text(model.statusText)
                            .font(InkFont.body(11.5))
                            .foregroundColor(InkColor.inkSoft)
                        Spacer(minLength: 0)
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 10).fill(InkColor.paperRaised))
                }

                if let error = model.errorMessage {
                    InkNotice(level: .danger, text: error)
                }

                if let result = model.result {
                    resultBody(result)
                } else if !model.isBusy {
                    introCard
                }

                GlossaryLink(detail: "Rootful、Rootless、Filter plist、postinst、SpringBoard…都能点开看人话")
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 26)
        }
        .onAppear { consumeExternalImport() }
        .onReceive(InkImportRouter.shared.$pending) { _ in consumeExternalImport() }
    }

    /// 从外部打开的 .deb
    private func consumeExternalImport() {
        guard let request = InkImportRouter.shared.pending, request.kind == .deb else { return }
        InkImportRouter.shared.consume(request)
        model.load(url: request.url)
    }

    // MARK: 未导入

    private var introCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            InkSectionTitle(title: "它会替你查什么", hint: "点示例即可体验")
            introRow("shippingbox", "包的结构", "ar 外壳里的 debian-binary、control、data，各自用的压缩格式。")
            introRow("doc.text.magnifyingglass", "安装脚本", "preinst / postinst 逐行过一遍：下载、强删、提权、常驻，一行行标红。")
            introRow("scope", "注入范围", "Filter plist 指向谁：SpringBoard、UIKit，还是你的银行和微信。")
            introRow("waveform.path.ecg", "动态库行为", "读钥匙串、看剪贴板、起进程、写死 IP 和网址，都从二进制里找出来。")
            introRow("folder.badge.questionmark", "文件落点", "哪些文件会写进 LaunchDaemons、/usr/bin、/System 这些敏感位置。")
            InkNotice(level: .info, text: "全部在本机解析：没有网络请求，也不会把包上传到任何服务器。")
        }
        .inkCard()
    }

    private func introRow(_ icon: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(InkColor.cinnabar)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(InkFont.label(12))
                    .foregroundColor(InkColor.ink)
                Text(detail)
                    .font(InkFont.body(10.8))
                    .foregroundColor(InkColor.inkFaint)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: 结果

    @ViewBuilder
    private func resultBody(_ result: DebScanResult) -> some View {
        DebOverviewCard(result: result)
        DebRatingCard(result: result)
        DebBehaviorCard(matrix: DebBehaviorAnalyzer.analyze(result))
        DebActionsCard(result: result)
        DebFindingsCard(result: result, showAll: $showAllFindings)
        DebControlCard(result: result)

        if !result.scripts.isEmpty {
            DebScriptsCard(scripts: result.scripts)
        }

        if !result.filters.isEmpty {
            DebFiltersCard(filters: result.filters)
        }

        if !result.binaries.isEmpty {
            DebBinariesCard(binaries: result.binaries)
        }

        DebFilesCard(files: result.files, sensitiveOnly: $sensitiveOnly)
        DebArchiveCard(archive: result.archive)
        DebLearnCard()
    }
}

// MARK: - 概览

struct DebOverviewCard: View {
    let result: DebScanResult

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                SealStamp(text: "包", size: 38)
                VStack(alignment: .leading, spacing: 3) {
                    Text(result.control.displayName)
                        .font(InkFont.heading(18))
                        .foregroundColor(InkColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(result.control.package)
                        .font(InkFont.mono(10.5))
                        .foregroundColor(InkColor.inkFaint)
                        .textSelection(.enabled)
                }
                Spacer(minLength: 0)
                DebRatingSeal(level: result.rating, size: 44)
            }

            HStack(spacing: 6) {
                InkBadge(text: "v\(result.control.version)")
                InkBadge(text: result.architecture.family, color: result.architecture.isKnown ? InkColor.jade : InkColor.ochre)
                if !result.control.section.isEmpty && result.control.section != "—" {
                    InkBadge(text: result.control.section, color: InkColor.gold)
                }
                Spacer(minLength: 0)
            }

            InkDivider()

            FactStrip(items: [
                ("包体积", Humanize.byteString(UInt64(result.fileSize))),
                ("文件", "\(result.regularFileCount)"),
                ("注入对象", "\(result.injectionTargets.count)")
            ])

            KeyValueGrid(rows: [
                ("作者", result.control.author),
                ("依赖", result.control.depends.isEmpty ? "没有声明" : result.control.depends),
                ("安装大小", result.control.installedSize.isEmpty ? "未声明" : result.control.installedSize + " KB"),
                ("主页", result.control.homepage.isEmpty ? "没有" : result.control.homepage),
                ("格式版本", "debian-binary " + result.archive.formatVersion)
            ])

            if !result.control.description.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Text("包描述")
                        .font(InkFont.label(10.5))
                        .foregroundColor(InkColor.inkFaint)
                    Text(result.control.description)
                        .font(InkFont.body(11))
                        .foregroundColor(InkColor.inkSoft)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 2)
            }
        }
        .inkCard()
    }
}

struct DebRatingSeal: View {
    let level: DebRiskLevel
    var size: CGFloat = 46

    var body: some View {
        ZStack {
            Circle()
                .fill(level.color.opacity(0.12))
                .overlay(Circle().stroke(level.color.opacity(0.55), lineWidth: 1.2))
            VStack(spacing: 0) {
                Text(level.title)
                    .font(.system(size: size * 0.42, weight: .bold, design: .serif))
                    .foregroundColor(level.color)
                Text(level.plainTitle)
                    .font(.system(size: size * 0.15, weight: .medium))
                    .foregroundColor(level.color.opacity(0.85))
            }
        }
        .frame(width: size, height: size)
    }
}

// MARK: - 评级

struct DebRatingCard: View {
    let result: DebScanResult

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .top, spacing: 10) {
                DebRatingSeal(level: result.rating, size: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text(result.ratingHeadline)
                        .font(InkFont.heading(15))
                        .foregroundColor(InkColor.ink)
                    Text(result.summary)
                        .font(InkFont.body(11.3))
                        .foregroundColor(InkColor.inkSoft)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }

            HStack(spacing: 8) {
                levelPill("红", result.findings.filter { $0.level == .red }.count, .red)
                levelPill("黄", result.findings.filter { $0.level == .yellow }.count, .yellow)
                levelPill("绿", result.findings.filter { $0.level == .green }.count, .green)
            }

            if !result.archive.warnings.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(result.archive.warnings.indices, id: \.self) { index in
                        InkNotice(level: .warning, text: result.archive.warnings[index])
                    }
                }
            }
        }
        .inkCard()
    }

    private func levelPill(_ title: String, _ count: Int, _ level: DebRiskLevel) -> some View {
        HStack(spacing: 5) {
            Circle().fill(level.color).frame(width: 6, height: 6)
            Text("\(title) \(count)")
                .font(InkFont.label(11))
                .foregroundColor(count == 0 ? InkColor.inkFaint : level.color)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 8).fill(level.softColor))
    }
}

// MARK: - 结论清单

struct DebFindingsCard: View {
    let result: DebScanResult
    @Binding var showAll: Bool

    private var ordered: [DebFinding] {
        result.findings.sorted { $0.level > $1.level }
    }

    var body: some View {
        FoldCard(title: "结论清单", subtitle: "\(result.findings.count) 条，按危险程度排序") {
            if result.findings.isEmpty {
                InkNotice(level: .success, text: "没有需要提醒的条目：没有安装脚本、没有全局注入、也没有可疑的动态库行为。")
            } else {
                let visible = showAll ? ordered : Array(ordered.prefix(8))
                ForEach(visible) { finding in
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: finding.level.icon)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(finding.level.color)
                            .frame(width: 16)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 5) {
                                InkBadge(text: finding.category, color: finding.level.color)
                                Spacer(minLength: 0)
                            }
                            Text(finding.title)
                                .font(InkFont.label(12))
                                .foregroundColor(InkColor.ink)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(finding.detail)
                                .font(InkFont.body(10.6))
                                .foregroundColor(InkColor.inkFaint)
                                .lineSpacing(1.5)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.vertical, 4)
                    if finding.id != visible.last?.id { InkDivider() }
                }
                if ordered.count > 8 {
                    InkTapButton(title: showAll ? "收起" : "展开全部 \(ordered.count) 条", icon: showAll ? "chevron.up" : "chevron.down") {
                        withAnimation(.easeInOut(duration: 0.16)) { showAll.toggle() }
                    }
                }
            }
        }
    }
}

// MARK: - control 元数据

struct DebControlCard: View {
    let result: DebScanResult

    var body: some View {
        FoldCard(title: "元数据与架构", subtitle: result.control.architecture) {
            KeyValueGrid(rows: [
                ("Package", result.control.package),
                ("Name", result.control.name.isEmpty ? "没有单独声明" : result.control.name),
                ("Version", result.control.version),
                ("Architecture", result.control.architecture),
                ("Author", result.control.author),
                ("Maintainer", result.control.maintainer)
            ])

            if !result.control.depends.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("依赖（Depends）")
                        .font(InkFont.label(10.5))
                        .foregroundColor(InkColor.inkFaint)
                    Text(result.control.depends)
                        .font(InkFont.mono(10))
                        .foregroundColor(InkColor.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
                .padding(.top, 6)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 5) {
                    Text("这包装在哪")
                        .font(InkFont.label(11))
                        .foregroundColor(InkColor.inkFaint)
                    if result.architecture.family == "Rootful" {
                        TermChipKey(key: "rootful")
                    } else if result.architecture.family == "Rootless" {
                        TermChipKey(key: "rootless")
                    } else if result.architecture.family == "Roothide" {
                        TermChipKey(key: "roothide")
                    }
                    Spacer(minLength: 0)
                }
                Text(result.architecture.detail)
                    .font(InkFont.body(11))
                    .foregroundColor(InkColor.inkSoft)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                if !result.architecture.installNote.isEmpty {
                    Text(result.architecture.installNote)
                        .font(InkFont.body(10.5))
                        .foregroundColor(InkColor.inkFaint)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.top, 8)
        }
    }
}

// MARK: - 安装脚本

struct DebScriptsCard: View {
    let scripts: [DebScript]

    var body: some View {
        FoldCard(title: "安装脚本", subtitle: "\(scripts.count) 个 · 以 root 运行") {
            ForEach(scripts.indices, id: \.self) { index in
                let script = scripts[index]
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        InkBadge(text: script.name, color: script.level.color)
                        if script.redCount > 0 {
                            InkBadge(text: "\(script.redCount) 行红", color: InkColor.cinnabar)
                        }
                        if script.yellowCount > 0 {
                            InkBadge(text: "\(script.yellowCount) 行黄", color: InkColor.ochre)
                        }
                        Spacer(minLength: 0)
                        Text(Humanize.byteString(UInt64(script.size)))
                            .font(InkFont.body(9.5))
                            .foregroundColor(InkColor.inkFaint)
                    }
                    Text(script.path)
                        .font(InkFont.mono(9.5))
                        .foregroundColor(InkColor.inkFaint)

                    if let note = script.note {
                        InkNotice(level: .warning, text: note)
                    }

                    let notable = script.lines.filter { $0.note != nil }
                    if !notable.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(notable) { line in
                                HStack(alignment: .top, spacing: 6) {
                                    Text("第 \(line.number) 行")
                                        .font(InkFont.label(9.5))
                                        .foregroundColor((line.level ?? .yellow).color)
                                        .frame(width: 46, alignment: .leading)
                                    Text(line.note ?? "")
                                        .font(InkFont.body(10.3))
                                        .foregroundColor(InkColor.inkSoft)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Spacer(minLength: 0)
                                }
                            }
                        }
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(InkColor.paperDeep.opacity(0.35)))
                    }

                    DebScriptCodeView(script: script)
                }
                .padding(.vertical, 4)
                if index < scripts.count - 1 { InkDivider().padding(.vertical, 6) }
            }
        }
    }
}

struct DebScriptCodeView: View {
    let script: DebScript

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 1) {
                ForEach(script.lines.prefix(240)) { line in
                    HStack(alignment: .top, spacing: 7) {
                        Text("\(line.number)")
                            .font(InkFont.mono(8.8))
                            .foregroundColor(InkColor.inkFaint.opacity(0.7))
                            .frame(width: 20, alignment: .trailing)
                        Text(line.text.isEmpty ? " " : line.text)
                            .font(InkFont.mono(9.6))
                            .foregroundColor(textColor(for: line))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 1.8)
                    .padding(.horizontal, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 3)
                            .fill(line.level == .red ? InkColor.cinnabar.opacity(0.085)
                                  : (line.level == .yellow ? InkColor.ochre.opacity(0.10) : Color.clear))
                    )
                }
                if script.lines.count > 240 {
                    Text("…（脚本较长，只显示前 240 行，共 \(script.lines.count) 行）")
                        .font(InkFont.body(9.5))
                        .foregroundColor(InkColor.inkFaint)
                        .padding(.top, 4)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: 240)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(InkColor.paperDeep.opacity(0.55))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(InkColor.lineFaint, lineWidth: 0.7))
        )
    }

    private func textColor(for line: DebScriptLine) -> Color {
        if line.text.trimmingCharacters(in: .whitespaces).hasPrefix("#") { return InkColor.inkFaint }
        switch line.level {
        case .red: return InkColor.cinnabar
        case .yellow: return InkColor.ochre
        default: return InkColor.inkSoft
        }
    }
}

// MARK: - 注入范围

struct DebFiltersCard: View {
    let filters: [DebFilter]

    var body: some View {
        FoldCard(title: "注入范围（Filter plist）", subtitle: "\(filters.count) 个过滤器") {
            ForEach(filters.indices, id: \.self) { index in
                let filter = filters[index]
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 6) {
                        InkBadge(text: filter.dylibName, color: filter.level.color)
                        InkBadge(text: filter.level.plainTitle, color: filter.level.color)
                        Spacer(minLength: 0)
                        TermChipKey(key: "filter-plist")
                    }
                    Text(filter.path)
                        .font(InkFont.mono(9.5))
                        .foregroundColor(InkColor.inkFaint)
                        .textSelection(.enabled)

                    if let note = filter.parseNote {
                        InkNotice(level: .warning, text: note)
                    }

                    if !filter.reasons.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(filter.reasons.indices, id: \.self) { reasonIndex in
                                let reason = filter.reasons[reasonIndex]
                                HStack(alignment: .top, spacing: 6) {
                                    Image(systemName: "arrow.turn.down.right")
                                        .font(.system(size: 9, weight: .semibold))
                                        .foregroundColor(filter.level.color)
                                        .padding(.top, 2)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(reason.title)
                                            .font(InkFont.label(11))
                                            .foregroundColor(InkColor.ink)
                                        Text(reason.detail)
                                            .font(InkFont.body(10.3))
                                            .foregroundColor(InkColor.inkFaint)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    Spacer(minLength: 0)
                                }
                            }
                        }
                    }

                    if !filter.bundles.isEmpty {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Bundles（\(filter.bundles.count)）")
                                .font(InkFont.label(10))
                                .foregroundColor(InkColor.inkFaint)
                            ForEach(filter.bundles.indices, id: \.self) { bundleIndex in
                                let bundle = filter.bundles[bundleIndex]
                                HStack(spacing: 5) {
                                    Circle()
                                        .fill(bundleLevel(bundle).color)
                                        .frame(width: 4, height: 4)
                                    Text(bundle)
                                        .font(InkFont.mono(9.6))
                                        .foregroundColor(bundleLevel(bundle) == .green ? InkColor.inkSoft : bundleLevel(bundle).color)
                                        .textSelection(.enabled)
                                    Spacer(minLength: 0)
                                }
                            }
                        }
                    }

                    if !filter.executables.isEmpty {
                        HStack(spacing: 5) {
                            Text("Executables")
                                .font(InkFont.label(10))
                                .foregroundColor(InkColor.inkFaint)
                            Text(filter.executables.joined(separator: " · "))
                                .font(InkFont.mono(9.6))
                                .foregroundColor(InkColor.inkSoft)
                            Spacer(minLength: 0)
                        }
                    }

                    if !filter.classes.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Classes（\(filter.classes.count)）")
                                .font(InkFont.label(10))
                                .foregroundColor(InkColor.inkFaint)
                            Text(filter.classes.prefix(6).joined(separator: " · ") + (filter.classes.count > 6 ? " …" : ""))
                                .font(InkFont.mono(9.6))
                                .foregroundColor(InkColor.inkFaint)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(.vertical, 4)
                if index < filters.count - 1 { InkDivider().padding(.vertical, 6) }
            }
        }
    }

    private func bundleLevel(_ bundle: String) -> DebRiskLevel {
        let lower = bundle.lowercased()
        if lower == "com.apple.springboard" || lower == "com.apple.uikit" { return .red }
        let sensitive = ["passbook", "wallet", "icbc", "cmbchina", "bankcomm", "chinamworld",
                         "abchina", "bankofchina", "unionpay", "alipay", "tencent.xin", "mqq",
                         "taobao", "paypal", "chase", "wellsfargo", "bankofamerica",
                         "mobilesafari", "mobilemail", "mobilesms", "mobilephone"]
        if sensitive.contains(where: { lower.hasPrefix($0) }) { return .red }
        if lower.contains("bank") || lower.contains("wallet") || lower.contains("pay") { return .yellow }
        return .green
    }
}

// MARK: - 动态库

struct DebBinariesCard: View {
    let binaries: [DebBinaryScan]

    var body: some View {
        FoldCard(title: "动态库行为", subtitle: "\(binaries.count) 个二进制") {
            ForEach(binaries.indices, id: \.self) { index in
                let binary = binaries[index]
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        InkBadge(text: DebScanner.shortName(binary.path), color: binary.level.color)
                        InkBadge(text: binary.architecture, color: InkColor.inkSoft)
                        Spacer(minLength: 0)
                        Text(Humanize.byteString(UInt64(binary.size)))
                            .font(InkFont.body(9.5))
                            .foregroundColor(InkColor.inkFaint)
                    }
                    Text(binary.path)
                        .font(InkFont.mono(9.5))
                        .foregroundColor(InkColor.inkFaint)
                        .textSelection(.enabled)

                    if let note = binary.note {
                        InkNotice(level: .warning, text: note)
                    }

                    if binary.isMachO {
                        KeyValueGrid(rows: [
                            ("文件类型", binary.fileType),
                            ("最低系统", binary.minimumOS ?? "未声明")
                        ])
                    }

                    if !binary.dependencies.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("依赖（LC_LOAD_DYLIB）")
                                .font(InkFont.label(10))
                                .foregroundColor(InkColor.inkFaint)
                            ForEach(binary.dependencies.indices, id: \.self) { depIndex in
                                Text(binary.dependencies[depIndex])
                                    .font(InkFont.mono(9.2))
                                    .foregroundColor(InkColor.inkSoft)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .textSelection(.enabled)
                            }
                        }
                    }

                    if binary.flags.isEmpty {
                        Text("没有在二进制里发现钥匙串、剪贴板、起进程、写死 IP 之类的特征。")
                            .font(InkFont.body(10.5))
                            .foregroundColor(InkColor.inkFaint)
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(binary.flags) { flag in
                                HStack(alignment: .top, spacing: 7) {
                                    Image(systemName: flag.level.icon)
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundColor(flag.level.color)
                                        .padding(.top, 1)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(flag.title)
                                            .font(InkFont.label(11.2))
                                            .foregroundColor(InkColor.ink)
                                        Text(flag.note)
                                            .font(InkFont.body(10.3))
                                            .foregroundColor(InkColor.inkFaint)
                                            .fixedSize(horizontal: false, vertical: true)
                                        Text(flag.evidence)
                                            .font(InkFont.mono(9))
                                            .foregroundColor(InkColor.inkFaint.opacity(0.9))
                                            .lineLimit(2)
                                            .textSelection(.enabled)
                                    }
                                    Spacer(minLength: 0)
                                }
                            }
                        }
                    }
                }
                .padding(.vertical, 4)
                if index < binaries.count - 1 { InkDivider().padding(.vertical, 6) }
            }
        }
    }
}

// MARK: - 文件落点

struct DebFilesCard: View {
    let files: [DebFileTarget]
    @Binding var sensitiveOnly: Bool

    private var visibleFiles: [DebFileTarget] {
        if sensitiveOnly {
            return files.filter { $0.isSensitive }
        }
        return files
    }

    var body: some View {
        FoldCard(title: "文件落点", subtitle: "\(files.count) 个条目 · \(files.filter { $0.isSensitive }.count) 个敏感位置") {
            HStack(spacing: 6) {
                toggleChip("全部", active: !sensitiveOnly) { sensitiveOnly = false }
                toggleChip("只看敏感", active: sensitiveOnly) { sensitiveOnly = true }
                Spacer(minLength: 0)
            }

            if visibleFiles.isEmpty {
                Text(sensitiveOnly ? "没有写到敏感位置的文件。" : "包里没有文件条目。")
                    .font(InkFont.body(11))
                    .foregroundColor(InkColor.inkFaint)
            } else {
                ForEach(visibleFiles) { file in
                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: file.kind == "目录" ? "folder" : (file.kind == "软链接" ? "link" : "doc"))
                            .font(.system(size: 9.5))
                            .foregroundColor(file.level?.color ?? InkColor.inkFaint)
                            .frame(width: 13)
                        VStack(alignment: .leading, spacing: 1.5) {
                            Text(file.path)
                                .font(InkFont.mono(9.4))
                                .foregroundColor(InkColor.inkSoft)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                            HStack(spacing: 5) {
                                if let level = file.level {
                                    Text(level.title)
                                        .font(InkFont.label(9))
                                        .foregroundColor(level.color)
                                }
                                Text(file.mode)
                                    .font(InkFont.mono(8.8))
                                    .foregroundColor(InkColor.inkFaint)
                                if file.kind != "目录" {
                                    Text(Humanize.byteString(UInt64(file.size)))
                                        .font(InkFont.body(9))
                                        .foregroundColor(InkColor.inkFaint)
                                }
                            }
                            if let note = file.note {
                                Text(note)
                                    .font(InkFont.body(9.8))
                                    .foregroundColor(InkColor.inkFaint)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 3)
                }
            }
        }
    }

    private func toggleChip(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(InkFont.label(10.5))
                .foregroundColor(active ? InkColor.paper : InkColor.inkSoft)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    Capsule().fill(active ? InkColor.cinnabar : InkColor.paperDeep.opacity(0.5))
                )
        }
        .buttonStyle(.plain)
        .padding(.bottom, 4)
    }
}

// MARK: - 包结构

struct DebArchiveCard: View {
    let archive: DebArchive

    var body: some View {
        FoldCard(title: "包结构（ar 归档）", subtitle: "\(archive.members.count) 个成员", initiallyExpanded: false) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(archive.members) { member in
                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: member.role.contains("control") ? "doc.text" : (member.role.contains("data") ? "shippingbox" : "doc"))
                            .font(.system(size: 10))
                            .foregroundColor(InkColor.cinnabar)
                            .frame(width: 14)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(member.name)
                                .font(InkFont.mono(10))
                                .foregroundColor(InkColor.ink)
                                .textSelection(.enabled)
                            Text("\(member.role) · \(member.compression.rawValue) · 压缩后 \(Humanize.byteString(UInt64(member.compressedSize))) · 解开 \(Humanize.byteString(UInt64(member.uncompressedSize)))")
                                .font(InkFont.body(9.8))
                                .foregroundColor(InkColor.inkFaint)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                    }
                }
                HStack {
                    TermChipKey(key: "deb-format")
                    Spacer(minLength: 0)
                }
            }
        }
    }
}

// MARK: - 术语小卡

struct DebLearnCard: View {
    private let items: [(String, String, String)] = [
        ("rootful", "Rootful", "文件直接写进 /，老越狱（unc0ver / checkra1n）用的布局。"),
        ("rootless", "Rootless", "文件都放进 /var/jb，新越狱（Dopamine / palera1n）的布局。"),
        ("filter-plist", "Filter plist", "告诉注入框架：这个库只进哪几个 App。没有 Filter 就是全局注入。"),
        ("postinst", "postinst", "安装完成后以 root 执行的脚本，能改任何文件——最值得逐行看的地方。"),
        ("springboard", "SpringBoard", "iOS 的桌面进程，管主屏、状态栏、锁屏；它一崩就白苹果。"),
        ("substrate", "Substrate / ElleKit", "越狱的注入框架，负责把 dylib 塞进目标 App 的进程。")
    ]

    var body: some View {
        FoldCard(title: "术语白话卡", subtitle: "6 个词，读懂这个页面", initiallyExpanded: false) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(items.indices, id: \.self) { index in
                    HStack(alignment: .top, spacing: 8) {
                        TermChipKey(key: items[index].0, fallbackTitle: items[index].1)
                        Text(items[index].2)
                            .font(InkFont.body(10.6))
                            .foregroundColor(InkColor.inkSoft)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }
}

// MARK: - 六维行为矩阵

struct DebBehaviorCard: View {
    let matrix: DebBehaviorMatrix
    @State private var expandedKey: String?

    var body: some View {
        FoldCard(title: "六维行为矩阵", subtitle: matrix.overall.plainTitle) {
            Text(matrix.headline)
                .font(InkFont.body(10.5))
                .foregroundColor(InkColor.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(matrix.dimensions) { dimension in
                VStack(alignment: .leading, spacing: 5) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            expandedKey = expandedKey == dimension.key ? nil : dimension.key
                        }
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: dimension.icon)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(dimension.level.color)
                                .frame(width: 18)
                            Text(dimension.name)
                                .font(InkFont.label(11.2))
                                .foregroundColor(InkColor.ink)
                            Spacer(minLength: 0)
                            RiskPill(text: dimension.level.plainTitle, color: dimension.level.color)
                            Text("\(dimension.confidence)%")
                                .font(InkFont.mono(8.8))
                                .foregroundColor(InkColor.inkFaint)
                        }
                    }
                    .buttonStyle(.plain)
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(InkColor.lineFaint.opacity(0.5))
                            Capsule().fill(dimension.level.color.opacity(0.6))
                                .frame(width: max(2, proxy.size.width * CGFloat(dimension.confidence) / 100))
                        }
                    }
                    .frame(height: 4)
                    Text(dimension.summary)
                        .font(InkFont.body(9.2))
                        .foregroundColor(InkColor.inkFaint)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineLimit(expandedKey == dimension.key ? nil : 2)
                    if expandedKey == dimension.key {
                        ForEach(dimension.evidences) { evidence in
                            VStack(alignment: .leading, spacing: 1) {
                                Text(evidence.source)
                                    .font(InkFont.mono(8))
                                    .foregroundColor(InkColor.gold)
                                    .lineLimit(1)
                                Text(evidence.text)
                                    .font(InkFont.mono(8.5))
                                    .foregroundColor(InkColor.inkSoft)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 6).fill(InkColor.paperDeep.opacity(0.35)))
                        }
                    }
                }
                .padding(.vertical, 4)
                InkDivider()
            }
            Text("置信度只表示证据是否直接（脚本逐字命中 > 路径匹配 > 关键词联想），不代表插件好坏。")
                .font(InkFont.body(8.8))
                .foregroundColor(InkColor.inkFaint)
        }
    }
}

// MARK: - 归档 / 导出 / AI

struct DebActionsCard: View {
    let result: DebScanResult
    @State private var archived = false

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                InkTapButton(title: archived ? "已归档" : "归档报告", icon: archived ? "checkmark" : "tray.and.arrow.down", filled: true) {
                    guard !archived else { return }
                    let matrix = DebBehaviorAnalyzer.analyze(result)
                    let markdown = DebBehaviorAnalyzer.markdown(matrix: matrix, result: result)
                    ReportCenter.save(kind: .deb,
                                      title: "DEB 安检 · \(result.control.package)",
                                      summary: "\(result.rating.title) · \(result.summary)",
                                      markdown: markdown + "\n\n---\n" + debSummary(result),
                                      sourceName: result.fileName)
                    archived = true
                }
                InkTapButton(title: "导出 Markdown", icon: "square.and.arrow.up") {
                    let matrix = DebBehaviorAnalyzer.analyze(result)
                    _ = FileStore.writeExport(name: "DEB安检-\(result.control.package).md",
                                              text: DebBehaviorAnalyzer.markdown(matrix: matrix, result: result))
                }
                Spacer(minLength: 0)
            }
            Button {
                AIInbox.shared.send(title: "DEB 脚本 · \(result.control.package)",
                                    prompt: AIPromptBuilder.debPrompt(result))
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles").font(.system(size: 11, weight: .semibold))
                    Text("交给 AI 分析安装脚本").font(InkFont.label(11.5))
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

    private func debSummary(_ result: DebScanResult) -> String {
        var lines: [String] = []
        lines.append("## 包信息")
        lines.append("- 包名：\(result.control.package)")
        lines.append("- 版本：\(result.control.version)")
        lines.append("- 架构：\(result.architecture.family)（\(result.architecture.raw)）")
        lines.append("- 评级：\(result.rating.title)")
        lines.append("- 文件数：\(result.regularFileCount) · 脚本：\(result.scripts.count) · 注入目标：\(result.injectionTargets.count)")
        return lines.joined(separator: "\n")
    }
}
