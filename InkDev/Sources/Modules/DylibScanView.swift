import SwiftUI

// MARK: - 视图模型

final class DylibViewModel: ObservableObject {
    @Published var analysis: DylibAnalysis?
    @Published var errorMessage: String?
    @Published var isBusy = false
    @Published var statusText = ""
    @Published var archived = false

    func load(url: URL) {
        isBusy = true
        errorMessage = nil
        archived = false
        statusText = "正在读 Mach-O 头部、依赖、符号与字符串，稍等一两秒…"
        DispatchQueue.global(qos: .userInitiated).async {
            let result = DylibAnalyzer.analyze(url: url)
            DispatchQueue.main.async {
                self.isBusy = false
                self.statusText = ""
                if let analysis = result.analysis {
                    self.analysis = analysis
                } else {
                    self.analysis = nil
                    self.errorMessage = result.error ?? "解析失败，未知原因。"
                }
            }
        }
    }

    func loadSample() {
        guard let url = SampleLibrary.dylib else {
            errorMessage = "内置示例缺失，请重新安装 App。"
            return
        }
        load(url: url)
    }

    func clear() {
        analysis = nil
        errorMessage = nil
        statusText = ""
        archived = false
    }

    func archive() {
        guard let analysis = analysis, !archived else { return }
        ReportCenter.save(kind: .dylib,
                          title: "DYLIB 检测 · \(analysis.fileName)",
                          summary: "\(analysis.overall.title) · \(analysis.summaryText)",
                          markdown: analysis.markdown,
                          sourceName: analysis.fileName)
        archived = true
    }
}

// MARK: - 主页面

struct DylibScanView: View {
    @StateObject private var model = DylibViewModel()

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 14) {
                InkPageHeader(title: "动态库检测 · .dylib",
                              subtitle: "一个 .dylib 会挂钩谁、读什么数据、往哪打电话 —— 全部在本机读出来",
                              seal: "库")
                StepGuideView(steps: [
                    "找到 .dylib：插件包里 Frameworks 或 /Library/MobileSubstrate/DynamicLibraries 下，也可能是别处发来的单个文件。",
                    "点「选择 .dylib 文件」或「加载示例 .dylib」；胖二进制、arm64 / arm64e / x86_64 切片都能读。",
                    "先看六项风险的颜色，再展开依赖链、Hook 特征、敏感行为与外联字符串逐条核对。"
                ], footNote: "提示：绿色不等于安全、红色也不等于病毒。它只把这个库「能做什么」摆出来，判断要结合你从哪拿到的它。")

                HStack(spacing: 8) {
                    SampleButton(title: "加载示例 .dylib", subtitle: "含 CydiaSubstrate、MSHookMessageEx、剪贴板与示例域名") {
                        model.loadSample()
                    }
                    Spacer(minLength: 0)
                    FileImportButton(kind: .dylib, label: "选择 .dylib 文件") { url in
                        model.load(url: url)
                    }
                }

                if model.isBusy {
                    BusyStrip(text: model.statusText)
                }

                if let error = model.errorMessage {
                    InkNotice(level: .danger, text: error)
                }

                if let analysis = model.analysis {
                    if analysis.isSample {
                        InkNotice(level: .info, text: "这是墨匠内置的示例文件：结构是真实的 Mach-O 动态库，依赖与字符串专为演示检测逻辑准备，不是可以安装的插件。")
                    }
                    resultBody(analysis)
                } else if !model.isBusy {
                    introCard
                }

                GlossaryLink(detail: "Mach-O、LC_LOAD_DYLIB、Substrate、fishhook、熵、硬编码 IP…都能点开看人话")
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 26)
        }
        .onAppear { consumeExternalImport() }
        .onReceive(InkImportRouter.shared.$pending) { _ in consumeExternalImport() }
    }

    private func consumeExternalImport() {
        guard let request = InkImportRouter.shared.pending, request.kind == .dylib else { return }
        InkImportRouter.shared.consume(request)
        model.load(url: request.url)
    }

    // MARK: 未导入

    private var introCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            InkSectionTitle(title: "它会替你查什么", hint: "点示例即可体验")
            introRow("shippingbox", "加载命令", "LC_ID_DYLIB 是谁，LC_LOAD_DYLIB / WEAK / REEXPORT 拉进来哪些库，其中哪些是越狱注入框架。")
            introRow("arrow.triangle.branch", "Hook 与代码改写", "Substrate、fishhook、Dobby、Frida、Logos、ObjC 运行时换实现，都会在符号与字符串里留下痕迹。")
            introRow("hand.raised", "敏感数据与系统能力", "钥匙串、剪贴板、通讯录、相册、定位、相机、麦克风，以及 dlopen / posix_spawn 这类动作。")
            introRow("arrow.up.right.circle", "外联线索", "从内嵌字符串里挑出网址、域名、硬编码 IP，并区分苹果系统域名与它自己的服务器。")
            introRow("square.stack.3d.up.slash", "加壳与混淆", "逐个区段算熵：正常代码段在 6–7 之间，接近 8 多半是加密或压缩过的载荷。")
            InkNotice(level: .info, text: "全部在本机解析：没有网络请求，也不会把库上传到任何服务器。")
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
    private func resultBody(_ analysis: DylibAnalysis) -> some View {
        DylibOverviewCard(analysis: analysis)
        DylibVerdictCard(analysis: analysis)
        DylibRiskCard(analysis: analysis)
        DylibActionsCard(analysis: analysis, archived: model.archived) {
            model.archive()
        }
        DylibDependencyCard(analysis: analysis)
        DylibHookCard(analysis: analysis)
        DylibBehaviorCard(analysis: analysis)
        DylibEndpointCard(analysis: analysis)
        DylibSlicesCard(analysis: analysis)
        DylibLearnCard()
    }
}

// MARK: - 概览

struct DylibOverviewCard: View {
    let analysis: DylibAnalysis

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                SealStamp(text: "库", size: 38)
                VStack(alignment: .leading, spacing: 3) {
                    Text(analysis.fileName)
                        .font(InkFont.heading(17))
                        .foregroundColor(InkColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(analysis.summaryText)
                        .font(InkFont.body(10.5))
                        .foregroundColor(InkColor.inkFaint)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                DebRatingSeal(level: analysis.overall, size: 44)
            }

            HStack(spacing: 6) {
                InkBadge(text: analysis.archList)
                InkBadge(text: analysis.isFat ? "胖二进制" : "单切片",
                         color: analysis.isFat ? InkColor.gold : InkColor.inkSoft)
                if let primary = analysis.primarySlice {
                    InkBadge(text: primary.fileType, color: InkColor.jade)
                }
                Spacer(minLength: 0)
            }

            InkDivider()

            FactStrip(items: [
                ("切片", "\(analysis.slices.count)"),
                ("依赖", "\(analysis.dependencies.count)"),
                ("Hook 痕迹", "\(analysis.hooks.count)")
            ])

            KeyValueGrid(rows: rows)
        }
        .inkCard()
    }

    private var rows: [(String, String)] {
        var result: [(String, String)] = []
        if let primary = analysis.primarySlice {
            result.append(("编译平台", primary.platformLine))
            if let sdk = primary.sdkVersion {
                result.append(("SDK", sdk))
            }
            if let install = primary.installName {
                result.append(("自身 ID", install))
            }
            if !primary.uuid.isEmpty {
                result.append(("UUID", primary.uuid))
            }
            result.append(("代码签名", primary.hasCodeSignature ? "有签名块" : "没有签名块"))
            if primary.cryptid != 0 {
                result.append(("加密头", "cryptid = \(primary.cryptid)"))
            }
        }
        result.append(("可读字符串", "\(analysis.stringCount) 条"))
        result.append(("SHA-256", String(analysis.sha256.prefix(32)) + "…"))
        return result
    }
}

// MARK: - 白话结论

struct DylibVerdictCard: View {
    let analysis: DylibAnalysis

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .top, spacing: 10) {
                DebRatingSeal(level: analysis.overall, size: 42)
                VStack(alignment: .leading, spacing: 3) {
                    Text(analysis.headline)
                        .font(InkFont.heading(15))
                        .foregroundColor(InkColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(analysis.overall.plainTitle)
                        .font(InkFont.body(11))
                        .foregroundColor(analysis.overall.color)
                }
                Spacer(minLength: 0)
            }

            HStack(spacing: 8) {
                levelPill("红", analysis.risk.filter { $0.level == .red }.count, .red)
                levelPill("黄", analysis.risk.filter { $0.level == .yellow }.count, .yellow)
                levelPill("绿", analysis.risk.filter { $0.level == .green }.count, .green)
            }

            if let primary = analysis.primarySlice {
                Text(primary.note)
                    .font(InkFont.body(11))
                    .foregroundColor(InkColor.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 8) {
                ForEach(analysis.verdict.components(separatedBy: "\n\n").filter { !$0.isEmpty }, id: \.self) { paragraph in
                    Text(paragraph)
                        .font(InkFont.body(11.5))
                        .foregroundColor(InkColor.inkSoft)
                        .lineSpacing(2.4)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if let warning = analysis.combinationWarning {
                InkNotice(level: .warning, text: warning)
            }

            VStack(alignment: .leading, spacing: 5) {
                ForEach(analysis.advice.indices, id: \.self) { index in
                    HStack(alignment: .top, spacing: 6) {
                        Text("·")
                            .font(InkFont.label(12))
                            .foregroundColor(InkColor.gold)
                        Text(analysis.advice[index])
                            .font(InkFont.body(10.5))
                            .foregroundColor(InkColor.inkFaint)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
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

// MARK: - 六项风险

struct DylibRiskCard: View {
    let analysis: DylibAnalysis

    var body: some View {
        FoldCard(title: "风险分项", subtitle: "\(analysis.risk.count) 项 · 按严重程度排") {
            ForEach(analysis.risk.sorted { $0.level > $1.level }) { dimension in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 7) {
                        Image(systemName: dimension.icon)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(dimension.level.color)
                            .frame(width: 16)
                        Text(dimension.name)
                            .font(InkFont.label(12))
                            .foregroundColor(InkColor.ink)
                        Spacer(minLength: 0)
                        Text("置信度 \(dimension.confidence)%")
                            .font(InkFont.body(9.5))
                            .foregroundColor(InkColor.inkFaint)
                        RiskPill(text: dimension.level.plainTitle, color: dimension.level.color)
                    }
                    Text(dimension.summary)
                        .font(InkFont.body(10.8))
                        .foregroundColor(InkColor.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                    ForEach(dimension.points.indices, id: \.self) { index in
                        HStack(alignment: .top, spacing: 6) {
                            Rectangle()
                                .fill(dimension.level.color.opacity(0.55))
                                .frame(width: 2.5, height: 10)
                                .padding(.top, 4)
                            Text(dimension.points[index])
                                .font(InkFont.body(10.3))
                                .foregroundColor(InkColor.inkFaint)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                    }
                }
                .padding(.vertical, 5)
                if dimension.id != analysis.risk.sorted(by: { $0.level > $1.level }).last?.id {
                    InkDivider()
                }
            }
        }
    }
}

// MARK: - 报告动作

struct DylibActionsCard: View {
    let analysis: DylibAnalysis
    let archived: Bool
    let onArchive: () -> Void

    @State private var exportedNote: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                InkTapButton(title: archived ? "已存入报告中心" : "存入报告中心",
                             icon: archived ? "checkmark" : "tray.and.arrow.down",
                             filled: true) {
                    onArchive()
                }
                InkTapButton(title: "导出 Markdown", icon: "doc.text") {
                    let url = FileStore.writeExport(name: "DYLIB检测-\(safeName).md", text: analysis.markdown)
                    exportedNote = url == nil ? "导出失败，可能存储空间不够。" : "已导出到「文件 → 我的 iPhone → 墨匠 → 墨匠导出」。"
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                InkTapButton(title: "导出 PDF", icon: "doc.richtext") {
                    let report = ReportCenter.save(kind: .dylib,
                                                   title: "DYLIB 检测 · \(analysis.fileName)",
                                                   summary: "\(analysis.overall.title) · \(analysis.summaryText)",
                                                   markdown: analysis.markdown,
                                                   sourceName: analysis.fileName)
                    let url = ReportPDF.export(report)
                    exportedNote = url == nil ? "PDF 导出失败，可能存储空间不够。" : "PDF 已生成，在「墨匠导出」里，也在报告中心。"
                }
                Spacer(minLength: 0)
            }
            if let note = exportedNote {
                InkNotice(level: .success, text: note)
            }
        }
        .inkCard()
    }

    private var safeName: String {
        let base = analysis.fileName.components(separatedBy: ".").first ?? analysis.fileName
        return base.isEmpty ? "dylib" : base
    }
}

// MARK: - 依赖链

struct DylibDependencyCard: View {
    let analysis: DylibAnalysis

    var body: some View {
        FoldCard(title: "依赖链", subtitle: "\(analysis.dependencies.count) 个 · 越狱 \(analysis.jailbreakDependencyCount) 个") {
            if analysis.dependencies.isEmpty {
                InkNotice(level: .success, text: "没有任何 LC_LOAD_DYLIB 依赖：它是一个自给自足的库，也不需要注入框架。")
            } else {
                ForEach(analysis.dependencies.indices, id: \.self) { index in
                    let dep = analysis.dependencies[index]
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            InkBadge(text: dep.kind.title, color: dep.level.color)
                            InkBadge(text: dep.category.title, color: dep.isJailbreak ? InkColor.ochre : InkColor.inkFaint)
                            Spacer(minLength: 0)
                        }
                        Text(dep.path)
                            .font(InkFont.mono(9.8))
                            .foregroundColor(InkColor.inkSoft)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(dep.plain)
                            .font(InkFont.body(10.3))
                            .foregroundColor(InkColor.inkFaint)
                            .fixedSize(horizontal: false, vertical: true)
                        if dep.currentVersion != "0.0" {
                            Text("当前版本 \(dep.currentVersion) · 兼容版本 \(dep.compatibilityVersion)")
                                .font(InkFont.body(9.3))
                                .foregroundColor(InkColor.inkFaint.opacity(0.85))
                        }
                    }
                    .padding(.vertical, 4)
                    if index < analysis.dependencies.count - 1 { InkDivider() }
                }
            }
        }
    }
}

// MARK: - Hook 特征

struct DylibHookCard: View {
    let analysis: DylibAnalysis

    var body: some View {
        FoldCard(title: "Hook 与代码改写", subtitle: "\(analysis.hooks.count) 处") {
            if analysis.hooks.isEmpty {
                InkNotice(level: .success, text: "符号与字符串里都没有 Substrate / fishhook / Dobby / Frida / Logos 的痕迹，也没有反调试与修改内存权限的动作。")
            } else {
                ForEach(analysis.hooks.indices, id: \.self) { index in
                    let hook = analysis.hooks[index]
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            InkBadge(text: hook.name, color: hook.level.color)
                            InkBadge(text: hook.family, color: InkColor.gold)
                            Spacer(minLength: 0)
                            RiskPill(text: hook.level.plainTitle, color: hook.level.color)
                        }
                        Text(hook.plain)
                            .font(InkFont.body(10.8))
                            .foregroundColor(InkColor.inkSoft)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("证据：\(hook.evidence)")
                            .font(InkFont.mono(9.5))
                            .foregroundColor(InkColor.inkFaint)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 4)
                    if index < analysis.hooks.count - 1 { InkDivider() }
                }
            }
        }
    }
}

// MARK: - 敏感行为

struct DylibBehaviorCard: View {
    let analysis: DylibAnalysis

    var body: some View {
        FoldCard(title: "敏感行为", subtitle: "\(analysis.privacy.count) 类") {
            if analysis.privacy.isEmpty {
                InkNotice(level: .success, text: "没有命中钥匙串、剪贴板、通讯录、相册、定位、相机、麦克风，也没有动态加载或起进程的动作。")
            } else {
                ForEach(analysis.privacy.indices, id: \.self) { index in
                    let item = analysis.privacy[index]
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            InkBadge(text: item.area, color: item.level.color)
                            Text(item.title)
                                .font(InkFont.label(11.5))
                                .foregroundColor(InkColor.ink)
                            Spacer(minLength: 0)
                        }
                        Text(item.apis.joined(separator: "  "))
                            .font(InkFont.mono(9.6))
                            .foregroundColor(InkColor.inkFaint)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                        Text(item.plain)
                            .font(InkFont.body(10.5))
                            .foregroundColor(InkColor.inkSoft)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 4)
                    if index < analysis.privacy.count - 1 { InkDivider() }
                }
            }
        }
    }
}

// MARK: - 外联线索

struct DylibEndpointCard: View {
    let analysis: DylibAnalysis

    private var grouped: [(DylibEndpointKind, [DylibEndpoint])] {
        let kinds: [DylibEndpointKind] = [.url, .domain, .ip, .bundleID]
        return kinds.compactMap { kind in
            let items = analysis.endpoints.filter { $0.kind == kind }
            return items.isEmpty ? nil : (kind, items)
        }
    }

    var body: some View {
        FoldCard(title: "外联字符串", subtitle: "\(analysis.endpoints.count) 条") {
            if analysis.endpoints.isEmpty {
                InkNotice(level: .success, text: "内嵌字符串里没有网址、域名或 IP：这个库看起来不自己联网。")
            } else {
                ForEach(grouped.indices, id: \.self) { groupIndex in
                    let group = grouped[groupIndex]
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Text(group.0.rawValue)
                                .font(InkFont.label(11))
                                .foregroundColor(InkColor.cinnabar)
                            Text("\(group.1.count) 条")
                                .font(InkFont.body(9.5))
                                .foregroundColor(InkColor.inkFaint)
                            Spacer(minLength: 0)
                        }
                        ForEach(group.1) { endpoint in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(endpoint.value)
                                    .font(InkFont.mono(10))
                                    .foregroundColor(endpoint.level.color)
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(endpoint.note)
                                    .font(InkFont.body(10))
                                    .foregroundColor(InkColor.inkFaint)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                    .padding(.vertical, 4)
                    if groupIndex < grouped.count - 1 { InkDivider() }
                }
            }
        }
    }
}

// MARK: - 切片与区段

struct DylibSlicesCard: View {
    let analysis: DylibAnalysis
    @State private var showAllSections = false

    var body: some View {
        FoldCard(title: "切片与区段", subtitle: "\(analysis.slices.count) 个切片") {
            ForEach(analysis.slices.indices, id: \.self) { index in
                let slice = analysis.slices[index]
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 6) {
                        InkBadge(text: slice.arch, color: InkColor.jade)
                        InkBadge(text: slice.fileType, color: InkColor.inkFaint)
                        InkBadge(text: slice.is64Bit ? "64 位" : "32 位", color: InkColor.inkFaint)
                        Spacer(minLength: 0)
                        Text(Humanize.byteString(UInt64(slice.sizeBytes)))
                            .font(InkFont.body(9.5))
                            .foregroundColor(InkColor.inkFaint)
                    }
                    KeyValueGrid(rows: [
                        ("平台", slice.platformLine),
                        ("SDK", slice.sdkVersion ?? "未声明"),
                        ("符号", slice.symbolLine),
                        ("Swift / ObjC", "\(slice.swiftSymbolCount) / \(slice.objcClassCount)"),
                        ("签名块", slice.hasCodeSignature ? "有" : "没有")
                    ])

                    if !slice.rpaths.isEmpty {
                        Text("搜索路径：" + slice.rpaths.joined(separator: " · "))
                            .font(InkFont.mono(9.3))
                            .foregroundColor(InkColor.inkFaint)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if !slice.sections.isEmpty {
                        let visible = showAllSections ? slice.sections : Array(slice.sections.prefix(6))
                        VStack(spacing: 0) {
                            HStack {
                                Text("区段").frame(width: 92, alignment: .leading)
                                Text("大小").frame(width: 62, alignment: .trailing)
                                Text("熵").frame(width: 54, alignment: .trailing)
                                Spacer(minLength: 0)
                            }
                            .font(InkFont.label(9.5))
                            .foregroundColor(InkColor.inkFaint)
                            .padding(.vertical, 3)
                            ForEach(visible) { section in
                                HStack {
                                    Text(section.title)
                                        .font(InkFont.mono(9.3))
                                        .foregroundColor(InkColor.inkSoft)
                                        .frame(width: 92, alignment: .leading)
                                        .lineLimit(1)
                                    Text(Humanize.byteString(section.size))
                                        .font(InkFont.mono(9.3))
                                        .foregroundColor(InkColor.inkFaint)
                                        .frame(width: 62, alignment: .trailing)
                                    Text(String(format: "%.2f", section.entropy))
                                        .font(InkFont.mono(9.3))
                                        .foregroundColor(section.level.color)
                                        .frame(width: 54, alignment: .trailing)
                                    Spacer(minLength: 0)
                                }
                                .padding(.vertical, 2)
                            }
                        }
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(InkColor.paperDeep.opacity(0.35)))
                        if slice.sections.count > 6 {
                            InkTapButton(title: showAllSections ? "收起区段" : "展开全部 \(slice.sections.count) 个区段",
                                         icon: showAllSections ? "chevron.up" : "chevron.down") {
                                withAnimation(.easeInOut(duration: 0.16)) { showAllSections.toggle() }
                            }
                        }
                    }
                }
                .padding(.vertical, 4)
                if index < analysis.slices.count - 1 { InkDivider().padding(.vertical, 4) }
            }
        }
    }
}

// MARK: - 术语

struct DylibLearnCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            InkSectionTitle(title: "三个常被误解的点", hint: "看颜色之前先看这里")
            learnRow("出现某个 API ≠ 恶意", "银行 App 也用钥匙串，输入法也读剪贴板。判断标准是「它同时具备哪些能力、有没有往外送」。")
            learnRow("依赖 CydiaSubstrate ≠ 病毒", "越狱插件就是靠它挂进目标进程的。它说明「这是越狱插件」，不说明「这是坏插件」。")
            learnRow("区段熵高才需要多想一步", "正常编译的代码段熵在 6–7 之间；接近 8 通常是加密、压缩或加壳的载荷。")
        }
        .inkCard()
    }

    private func learnRow(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(InkFont.label(11.5))
                .foregroundColor(InkColor.ink)
            Text(detail)
                .font(InkFont.body(10.5))
                .foregroundColor(InkColor.inkFaint)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 2)
    }
}
