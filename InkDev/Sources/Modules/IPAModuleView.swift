import SwiftUI
import UniformTypeIdentifiers

extension IPAAnalysis {
    /// 所有二进制里出现过的动态库（去重）
    var allDylibs: [DylibDependency] {
        var seen = Set<String>()
        var list: [DylibDependency] = []
        for binary in binaries {
            guard let machO = binary.machO else { continue }
            for dylib in machO.allDylibs where !seen.contains(dylib.path) {
                seen.insert(dylib.path)
                list.append(dylib)
            }
        }
        return list
    }
}

// MARK: - 视图模型

final class IPAViewModel: ObservableObject {
    @Published var analysis: IPAAnalysis?
    @Published var errorMessage: String?
    @Published var isBusy = false
    @Published var statusText = ""
    @Published var currentURL: URL?
    @Published var archive: ZipArchive?

    func load(url: URL) {
        isBusy = true
        errorMessage = nil
        statusText = "正在解包并解析，文件较大时需要几秒…"
        DispatchQueue.global(qos: .userInitiated).async {
            let result = IPAAnalyzer.analyze(url: url)
            let data = FileStore.data(url)
            let archive = data.flatMap { ZipArchive(data: $0) }
            DispatchQueue.main.async {
                self.isBusy = false
                if let analysis = result.analysis {
                    self.analysis = analysis
                    self.currentURL = url
                    self.archive = archive
                    self.statusText = ""
                } else {
                    self.analysis = nil
                    self.errorMessage = result.error ?? "解析失败，未知原因。"
                    self.statusText = ""
                }
            }
        }
    }

    func loadSample() {
        guard let url = SampleLibrary.ipa else {
            errorMessage = "内置示例缺失，请重新安装 App。"
            return
        }
        load(url: url)
    }

    func clear() {
        analysis = nil
        errorMessage = nil
        statusText = ""
        currentURL = nil
        archive = nil
    }
}

// MARK: - 主页面

struct IPASingleView: View {
    @ObservedObject var model: IPAViewModel
    @State private var selectedBinary = 0
    @State private var showRawPlist = false
    @State private var selectedExtension: IPAExtensionInfo?

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 14) {
                InkPageHeader(title: "IPA 与 Mach-O 透视镜",
                              subtitle: "离线拆开 .ipa：看架构、依赖库、加密状态、真实权限与体积排行",
                              seal: "透")
                StepGuideView(steps: [
                    "准备一个 .ipa：从全能签 / 爱思助手导出，或在「文件」App 里找到它。",
                    "点下面「选择 .ipa 文件」，导入后自动解包（不会上传，全部在本机）。",
                    "先读「体检结论」，再展开 Mach-O、权限和体积排行逐项对照。"
                ], footNote: "提示：App Store 下载的包通常是加密的（cryptid = 1），重签也不能直接运行，需要先脱壳。")

                HStack(spacing: 8) {
                    SampleButton(title: "加载示例 IPA", subtitle: "真实结构的 12 个条目，可反复拆") {
                        selectedBinary = 0
                        model.loadSample()
                    }
                    Spacer(minLength: 0)
                    FileImportButton(kind: .ipa, label: "选择 .ipa 文件") { url in
                        selectedBinary = 0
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

                if let analysis = model.analysis {
                    analysisBody(analysis)
                } else if !model.isBusy {
                    introCard
                }

                GlossaryLink(detail: "cryptid、Entitlements、LC_LOAD_DYLIB、get-task-allow…都能点开看人话")
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 26)
        }
        .onAppear { consumeExternalImport() }
        .onReceive(InkImportRouter.shared.$pending) { _ in consumeExternalImport() }
    }

    /// 从「文件」App / 全能签「用其他应用打开」进来的 .ipa
    private func consumeExternalImport() {
        guard let request = InkImportRouter.shared.pending, request.kind == .ipa else { return }
        InkImportRouter.shared.consume(request)
        selectedBinary = 0
        model.load(url: request.url)
    }

    // MARK: 未导入时的介绍

    private var introCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            InkSectionTitle(title: "它能看到什么", hint: "点示例即可体验")
            introRow("shippingbox", "包的真面目", "主 App、扩展、Framework 各有哪些，谁最占体积。")
            introRow("cpu", "Mach-O 头", "架构、最低系统、SDK、加密标志、代码签名大小。")
            introRow("link", "依赖的动态库", "启动前要加载哪些系统库或 @rpath 框架，缺一个就会闪退。")
            introRow("checkmark.shield", "真实权限", "从签名里抽出 Entitlements 原文，配中文解释。")
            InkNotice(level: .info, text: "所有解析都在手机本地完成，App 里没有任何联网代码。")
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

    // MARK: 分析结果

    @ViewBuilder
    private func analysisBody(_ analysis: IPAAnalysis) -> some View {
        IPAOverviewCard(analysis: analysis)

        if !analysis.warnings.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                InkSectionTitle(title: "体检结论", hint: "\(analysis.warnings.count) 条提醒")
                ForEach(analysis.warnings.indices, id: \.self) { index in
                    InkNotice(level: .warning, text: analysis.warnings[index])
                }
            }
            .inkCard()
        } else {
            InkNotice(level: .success, text: "体检通过：架构、签名、加密状态都没发现明显问题。")
        }

        FoldCard(title: "Mach-O 结构", subtitle: "\(analysis.binaries.count) 个二进制") {
            if analysis.binaries.isEmpty {
                Text("包里没有解析到可执行文件。")
                    .font(InkFont.body(11))
                    .foregroundColor(InkColor.inkFaint)
            } else {
                Picker("选择二进制", selection: $selectedBinary) {
                    ForEach(analysis.binaries.indices, id: \.self) { index in
                        Text(shortBinaryName(analysis.binaries[index].path)).tag(index)
                    }
                }
                .pickerStyle(.menu)
                .tint(InkColor.cinnabar)

                let index = min(max(0, selectedBinary), analysis.binaries.count - 1)
                let binary = analysis.binaries[index]
                if let machO = binary.machO, let slice = machO.primary {
                    MachODetailView(slice: slice, info: machO, path: binary.path, size: binary.size)
                } else {
                    InkNotice(level: .warning, text: "这个文件不是可解析的 Mach-O（可能是资源或已加密）。")
                }

                if analysis.binaries.count > 1 {
                    InkDivider().padding(.vertical, 4)
                    Text("包里全部二进制")
                        .font(InkFont.label(11))
                        .foregroundColor(InkColor.inkFaint)
                    ForEach(analysis.binaries.indices, id: \.self) { i in
                        HStack(spacing: 6) {
                            Text(shortBinaryName(analysis.binaries[i].path))
                                .font(InkFont.mono(10))
                                .foregroundColor(InkColor.inkSoft)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                            Text(Humanize.byteString(UInt64(analysis.binaries[i].size)))
                                .font(InkFont.body(9.5))
                                .foregroundColor(InkColor.inkFaint)
                        }
                    }
                }
            }
        }

        DylibCard(analysis: analysis)

        EntitlementsCard(entitlements: analysis.entitlements, source: analysis.entitlementsSource)

        if !analysis.extensions.isEmpty {
            FoldCard(title: "扩展与插件", subtitle: "\(analysis.extensions.count) 个 .appex", initiallyExpanded: false) {
                ForEach(analysis.extensions.indices, id: \.self) { index in
                    let ext = analysis.extensions[index]
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            InkBadge(text: ext.kind, color: InkColor.gold)
                            Spacer(minLength: 0)
                            if let crypt = ext.cryptid, crypt != 0 {
                                InkBadge(text: "cryptid \(crypt)", color: InkColor.cinnabar)
                            }
                        }
                        Text(ext.name)
                            .font(InkFont.label(12))
                            .foregroundColor(InkColor.ink)
                        Text(ext.bundleID)
                            .font(InkFont.mono(9.5))
                            .foregroundColor(InkColor.inkFaint)
                        Text("版本 \(ext.version) (\(ext.build)) · 最低 \(ext.minimumOS) · \(ext.architecture)")
                            .font(InkFont.body(10))
                            .foregroundColor(InkColor.inkSoft)
                    }
                    .padding(.vertical, 6)
                    if index < analysis.extensions.count - 1 { InkDivider() }
                }
            }
        }

        LargestFilesCard(analysis: analysis)

        FoldCard(title: "Info.plist 原文", subtitle: "可读 JSON 视图", initiallyExpanded: false) {
            if let json = analysis.app.plistJSON {
                InkCodeBlock(text: json, maxHeight: 260)
            } else {
                Text("没有可显示的 JSON。")
                    .font(InkFont.body(11))
                    .foregroundColor(InkColor.inkFaint)
            }
            HStack {
                InkTapButton(title: "导出可读 Info.plist.json", icon: "square.and.arrow.up") {
                    if let json = analysis.app.plistJSON,
                       let url = FileStore.writeExport(name: "Info.plist.json", text: json) {
                        model.statusText = "已导出：\(url.lastPathComponent)"
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 4)
        }
    }

    private func shortBinaryName(_ path: String) -> String {
        let components = path.components(separatedBy: "/")
        if let last = components.last, !last.isEmpty {
            if components.count >= 2 {
                return components[components.count - 2] + "/" + last
            }
            return last
        }
        return path
    }
}

// MARK: - 概览

struct IPAOverviewCard: View {
    let analysis: IPAAnalysis

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                SealStamp(text: "包", size: 38)
                VStack(alignment: .leading, spacing: 3) {
                    Text(analysis.app.displayName)
                        .font(InkFont.heading(18))
                        .foregroundColor(InkColor.ink)
                    Text(analysis.app.bundleID)
                        .font(InkFont.mono(10.5))
                        .foregroundColor(InkColor.inkFaint)
                        .textSelection(.enabled)
                }
                Spacer(minLength: 0)
            }

            HStack(spacing: 6) {
                InkBadge(text: "v\(analysis.app.shortVersion) (\(analysis.app.buildVersion))")
                InkBadge(text: "iOS \(analysis.app.minimumOS)+")
                if let slice = analysis.mainBinary?.machO?.primary {
                    InkBadge(text: slice.archName, color: InkColor.jade)
                }
                Spacer(minLength: 0)
            }

            InkDivider()

            FactStrip(items: [
                ("包体积", Humanize.byteString(UInt64(analysis.fileSize))),
                ("条目", "\(analysis.entryCount)"),
                ("框架", "\(analysis.frameworkNames.count)")
            ])

            KeyValueGrid(rows: [
                ("支持设备", analysis.app.deviceFamilies.isEmpty ? "—" : analysis.app.deviceFamilies.joined(separator: " / ")),
                ("可执行文件", analysis.app.executable.isEmpty ? "—" : analysis.app.executable),
                ("内嵌描述文件", analysis.app.embeddedProfileName ?? "没有（未签名包）"),
                ("描述文件剩余", profileDaysText),
                ("SwiftSupport", analysis.hasSwiftSupport ? "有（App Store 包结构）" : "没有"),
                ("SC_Info", analysis.hasSCInfo ? "有（App Store 加密痕迹）" : "没有")
            ])

            if !analysis.app.urlSchemes.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "link")
                        .font(.system(size: 10))
                        .foregroundColor(InkColor.inkFaint)
                    Text("URL Scheme")
                        .font(InkFont.body(10.5))
                        .foregroundColor(InkColor.inkFaint)
                    ForEach(analysis.app.urlSchemes.indices, id: \.self) { index in
                        Text(analysis.app.urlSchemes[index] + "://")
                            .font(InkFont.mono(10))
                            .foregroundColor(InkColor.cinnabar)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(InkColor.cinnabar.opacity(0.08)))
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .inkCard()
    }

    private var profileDaysText: String {
        if let days = analysis.app.embeddedProfileDaysLeft {
            if analysis.app.embeddedProfileExpired { return "已过期" }
            return "\(days) 天"
        }
        return "—"
    }
}

// MARK: - Mach-O 详情

struct MachODetailView: View {
    let slice: MachOSlice
    let info: MachOInfo
    let path: String
    let size: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(path)
                .font(InkFont.mono(9.5))
                .foregroundColor(InkColor.inkFaint)
                .textSelection(.enabled)

            KeyValueGrid(rows: [
                ("架构", slice.archName + (info.isFat ? "（胖二进制）" : "")),
                ("文件类型", slice.fileType),
                ("位数", slice.is64Bit ? "64 位" : "32 位"),
                ("最低系统", slice.minimumOS ?? "—"),
                ("编译 SDK", slice.sdkVersion ?? "—"),
                ("平台", slice.platform ?? "—"),
                ("大小", Humanize.byteString(UInt64(size))),
                ("UUID", slice.uuid.isEmpty ? "—" : slice.uuid),
                ("入口偏移", slice.entryOffset.map { Humanize.hex($0) } ?? "—")
            ])

            if let crypt = slice.cryptid {
                HStack(alignment: .top, spacing: 6) {
                    Text("加密状态")
                        .font(InkFont.body(11.5))
                        .foregroundColor(InkColor.inkFaint)
                        .frame(width: 92, alignment: .leading)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(crypt == 0 ? "cryptid = 0 · 未加密，可直接重签运行" : "cryptid = \(crypt) · 已加密（FairPlay），需要先脱壳")
                            .font(InkFont.body(11.5))
                            .foregroundColor(crypt == 0 ? InkColor.jade : InkColor.cinnabar)
                        TermChipKey(key: "cryptid")
                    }
                    Spacer(minLength: 0)
                }
            }

            if let sigSize = slice.codeSignatureSize, sigSize > 0 {
                HStack(spacing: 6) {
                    TermChipKey(key: "lc-code-signature")
                    Text("签名段 \(Humanize.byteString(UInt64(sigSize)))")
                        .font(InkFont.body(10.5))
                        .foregroundColor(InkColor.inkFaint)
                    Spacer(minLength: 0)
                }
            }

            if !slice.rpaths.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Text("RPATH 搜索路径")
                        .font(InkFont.label(10.5))
                        .foregroundColor(InkColor.inkFaint)
                    ForEach(slice.rpaths.indices, id: \.self) { index in
                        Text(slice.rpaths[index])
                            .font(InkFont.mono(9.5))
                            .foregroundColor(InkColor.inkSoft)
                    }
                }
            }
        }
    }
}

// MARK: - 依赖库

struct DylibCard: View {
    let analysis: IPAAnalysis

    var body: some View {
        FoldCard(title: "依赖的动态库", subtitle: "\(analysis.allDylibs.count) 个", initiallyExpanded: false) {
            if analysis.allDylibs.isEmpty {
                Text("没有 LC_LOAD_DYLIB 记录（可能是静态链接或已剥离）。")
                    .font(InkFont.body(11))
                    .foregroundColor(InkColor.inkFaint)
            } else {
                ForEach(analysis.allDylibs.indices, id: \.self) { index in
                    let dylib = analysis.allDylibs[index]
                    HStack(alignment: .top, spacing: 7) {
                        InkBadge(text: dylib.kind,
                                 color: dylib.kind == "加载" ? InkColor.inkSoft : InkColor.gold)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(dylib.path)
                                .font(InkFont.mono(9.8))
                                .foregroundColor(InkColor.inkSoft)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                            Text("版本 \(dylib.currentVersion) · 兼容 \(dylib.compatibilityVersion)")
                                .font(InkFont.body(9))
                                .foregroundColor(InkColor.inkFaint)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 3)
                }
                HStack {
                    TermChipKey(key: "LC_LOAD_DYLIB")
                    Spacer(minLength: 0)
                }
                .padding(.top, 2)
            }
        }
    }
}

// MARK: - 权限

struct EntitlementsCard: View {
    let entitlements: [String: Any]
    let source: String

    var body: some View {
        FoldCard(title: "真实权限（Entitlements）", subtitle: source) {
            if entitlements.isEmpty {
                Text("没有读到权限声明。可能这个包被剥掉了签名，或签名里没带 entitlements。")
                    .font(InkFont.body(11))
                    .foregroundColor(InkColor.inkFaint)
            } else {
                HStack(spacing: 6) {
                    TermChipKey(key: "entitlements")
                    Spacer(minLength: 0)
                }
                let keys = entitlements.keys.sorted()
                ForEach(keys, id: \.self) { key in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            Text(key)
                                .font(InkFont.mono(10))
                                .foregroundColor(InkColor.ink)
                                .textSelection(.enabled)
                            TermChipKey(key: key)
                            Spacer(minLength: 0)
                        }
                        Text(valueText(entitlements[key]))
                            .font(InkFont.body(10.5))
                            .foregroundColor(InkColor.inkSoft)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                    .padding(.vertical, 4)
                    InkDivider()
                }
            }
        }
    }

    private func valueText(_ value: Any?) -> String {
        guard let value = value else { return "—" }
        if let bool = value as? Bool {
            return bool ? "true（已授予）" : "false（未授予）"
        }
        if let string = value as? String {
            return string
        }
        if let array = value as? [Any] {
            if array.isEmpty { return "（空数组）" }
            return array.map { item -> String in
                if let string = item as? String { return string }
                return String(describing: item)
            }.joined(separator: "\n")
        }
        if let dict = value as? [String: Any] {
            return FormatTool.prettyJSON(FormatTool.jsonCompatible(dict)) ?? String(describing: dict)
        }
        return String(describing: value)
    }
}

// MARK: - 体积排行

struct LargestFilesCard: View {
    let analysis: IPAAnalysis

    var body: some View {
        FoldCard(title: "体积排行", subtitle: "解压后大小", initiallyExpanded: false) {
            let maxSize = analysis.largestFiles.map { $0.size }.max() ?? 1
            ForEach(analysis.largestFiles.indices, id: \.self) { index in
                let item = analysis.largestFiles[index]
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(shortName(item.name))
                            .font(InkFont.mono(9.5))
                            .foregroundColor(InkColor.inkSoft)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        Text(Humanize.byteString(UInt64(item.size)))
                            .font(InkFont.body(9.5))
                            .foregroundColor(InkColor.inkFaint)
                    }
                    GeometryReader { proxy in
                        let ratio = CGFloat(item.size) / CGFloat(max(1, maxSize))
                        ZStack(alignment: .leading) {
                            Capsule().fill(InkColor.lineFaint.opacity(0.5))
                            Capsule().fill(InkColor.cinnabar.opacity(0.55))
                                .frame(width: max(3, proxy.size.width * ratio))
                        }
                    }
                    .frame(height: 5)
                }
                .padding(.vertical, 3)
            }
        }
    }

    private func shortName(_ name: String) -> String {
        let components = name.components(separatedBy: "/")
        if components.count >= 2 {
            return components[components.count - 2] + "/" + (components.last ?? "")
        }
        return name
    }
}
