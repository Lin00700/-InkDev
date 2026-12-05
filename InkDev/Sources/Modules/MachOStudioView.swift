import SwiftUI

// MARK: - 视图模型

final class MachOStudioModel: ObservableObject {
    @Published var advanced: AdvancedMachO?
    @Published var dependencyForest: [MachODependencyNode] = []
    @Published var title = ""
    @Published var subtitle = ""
    @Published var isBusy = false
    @Published var errorMessage: String?

    func load(url: URL) {
        isBusy = true
        errorMessage = nil
        title = url.lastPathComponent
        subtitle = "本地文件"
        DispatchQueue.global(qos: .userInitiated).async {
            let data = FileStore.data(url)
            let result = data.flatMap { MachOAdvanced.analyze(data: $0, fileName: url.lastPathComponent) }
            DispatchQueue.main.async {
                self.isBusy = false
                if let result = result {
                    self.advanced = result
                } else {
                    self.errorMessage = "这不是可解析的 Mach-O（也可能是加了密的 FairPlay 可执行文件）。"
                }
            }
        }
    }

    func load(binary: IPABinaryInfo, archive: ZipArchive) {
        guard let entry = archive.entry(named: binary.path) else {
            errorMessage = "包内找不到这个二进制。"
            return
        }
        isBusy = true
        errorMessage = nil
        title = binary.path.components(separatedBy: "/").last ?? binary.path
        subtitle = binary.path
        DispatchQueue.global(qos: .userInitiated).async {
            let data = archive.extract(entry)
            let result = data.flatMap { MachOAdvanced.analyze(data: $0, fileName: self.title) }
            DispatchQueue.main.async {
                self.isBusy = false
                if let result = result {
                    self.advanced = result
                } else {
                    self.errorMessage = "这个文件不是可解析的 Mach-O。"
                }
            }
        }
    }

    func loadSample() {
        guard let url = SampleLibrary.ipa,
              let data = FileStore.data(url),
              let archive = ZipArchive(data: data),
              let analysis = IPAAnalyzer.analyze(url: url).analysis,
              let binary = analysis.binaries.first else {
            errorMessage = "内置示例缺失。"
            return
        }
        load(binary: binary, archive: archive)
        dependencyForest = MachOAdvanced.dependencyForest(analysis: analysis)
    }

    func setDependencies(from analysis: IPAAnalysis) {
        dependencyForest = MachOAdvanced.dependencyForest(analysis: analysis)
    }

    func clear() {
        advanced = nil
        dependencyForest = []
        errorMessage = nil
        title = ""
        subtitle = ""
    }
}

// MARK: - 页面

struct MachOStudioView: View {
    @ObservedObject var ipaModel: IPAViewModel
    @StateObject private var model = MachOStudioModel()
    @State private var symbolQuery = ""
    @State private var symbolFilter = 0
    @State private var binaryIndex = 0

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 14) {
                FeatureHeader(seal: "析",
                              title: "Mach-O 高级分析器",
                              subtitle: "完整加载命令、导入 / 导出符号表、节区统计、ARM64 指令构成与依赖树",
                              badge: "进阶")
                StepGuideView(title: "怎么用", steps: [
                    "可以直接选一个 Mach-O / dylib 文件，也可以从「单包」已导入的 IPA 里挑二进制。",
                    "先核对 LC_BUILD_VERSION、LC_ENCRYPTION_INFO_64 与 LC_LOAD_DYLIB：它们决定能不能启动。",
                    "符号表搜类名或方法名，比字符串扫描更能看清它到底调用了什么。"
                ], footNote: "符号表只做分类与可读提示；Swift / C++ 编码名可以用命令行 swift-demangle / c++filt 还原。")

                HStack(spacing: 8) {
                    SampleButton(title: "分析示例主程序", subtitle: "arm64 · 真实结构") {
                        model.loadSample()
                    }
                    Spacer(minLength: 0)
                    FileImportButton(kind: .any, label: "选择二进制") { url in
                        model.load(url: url)
                    }
                }

                if let analysis = ipaModel.analysis, let archive = ipaModel.archive, !analysis.binaries.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("从「单包」的 \(analysis.binaries.count) 个二进制中选择")
                            .font(InkFont.label(10.5))
                            .foregroundColor(InkColor.inkFaint)
                        Picker("二进制", selection: $binaryIndex) {
                            ForEach(analysis.binaries.indices, id: \.self) { index in
                                Text(shortName(analysis.binaries[index].path)).tag(index)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(InkColor.cinnabar)
                        HStack {
                            InkTapButton(title: "分析这个二进制", icon: "magnifyingglass") {
                                let index = min(max(0, binaryIndex), analysis.binaries.count - 1)
                                model.load(binary: analysis.binaries[index], archive: archive)
                                model.setDependencies(from: analysis)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                    .padding(11)
                    .background(RoundedRectangle(cornerRadius: 10).fill(InkColor.gold.opacity(0.05)))
                }

                if model.isBusy {
                    BusyStrip(text: "正在解析加载命令与符号表…")
                }
                if let error = model.errorMessage {
                    InkNotice(level: .danger, text: error)
                }

                if let advanced = model.advanced {
                    overview(advanced)
                    loadCommands(advanced)
                    sectionsCard(advanced)
                    instructionCard(advanced)
                    symbolsCard(advanced)
                    dependencyCard
                } else if !model.isBusy {
                    InkEmptyState(icon: "cpu", title: "还没有选择二进制",
                                  message: "选一个文件，或从上方已导入的 IPA 里挑一个。")
                }

                GlossaryLink(detail: "LC_SEGMENT_64、LC_SYMTAB、nlist_64、@rpath…都能点开看")
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 26)
        }
    }

    // MARK: 概览

    private func overview(_ advanced: AdvancedMachO) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 9) {
                SealStamp(text: "刀", size: 34)
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.title)
                        .font(InkFont.heading(16))
                        .foregroundColor(InkColor.ink)
                        .lineLimit(1)
                    Text(model.subtitle)
                        .font(InkFont.mono(9))
                        .foregroundColor(InkColor.inkFaint)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 0)
                InkBadge(text: advanced.archName, color: InkColor.jade)
            }
            KeyValueGrid(rows: [
                ("文件类型", advanced.fileTypeName),
                ("大小", Humanize.byteString(UInt64(advanced.fileSize))),
                ("加载命令", advanced.headerNote),
                ("节区", "\(advanced.sections.count)"),
                ("符号", advanced.symbolTableAvailable ? "\(advanced.symbolCount)" : "没有符号表"),
                ("导入 / 导出", "\(advanced.undefinedCount) / \(advanced.definedCount)")
            ])
        }
        .inkCard()
    }

    // MARK: 加载命令

    private func loadCommands(_ advanced: AdvancedMachO) -> some View {
        FoldCard(title: "加载命令", subtitle: "\(advanced.commands.count) 条", initiallyExpanded: false) {
            ForEach(advanced.commands.indices, id: \.self) { index in
                let command = advanced.commands[index]
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(command.name)
                            .font(InkFont.mono(9.8))
                            .foregroundColor(InkColor.cinnabar)
                        Spacer(minLength: 0)
                        Text("\(command.size) B")
                            .font(InkFont.body(8.8))
                            .foregroundColor(InkColor.inkFaint)
                    }
                    ForEach(command.fields.indices, id: \.self) { fieldIndex in
                        let field = command.fields[fieldIndex]
                        HStack(alignment: .top, spacing: 6) {
                            Text(field.0)
                                .font(InkFont.body(9.2))
                                .foregroundColor(InkColor.inkFaint)
                                .frame(width: 78, alignment: .leading)
                            Text(field.1)
                                .font(InkFont.mono(9))
                                .foregroundColor(InkColor.inkSoft)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(.vertical, 5)
                if index < advanced.commands.count - 1 { InkDivider() }
            }
        }
    }

    // MARK: 节区

    private func sectionsCard(_ advanced: AdvancedMachO) -> some View {
        FoldCard(title: "节区统计", subtitle: "\(advanced.sections.count) 个", initiallyExpanded: false) {
            if advanced.sections.isEmpty {
                Text("没有解析到节区（可能被裁剪）。")
                    .font(InkFont.body(10.5))
                    .foregroundColor(InkColor.inkFaint)
            } else {
                ForEach(advanced.sections) { section in
                    HStack(spacing: 6) {
                        Text(section.segment + "," + section.section)
                            .font(InkFont.mono(9.2))
                            .foregroundColor(InkColor.inkSoft)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        Text(Humanize.byteString(section.size))
                            .font(InkFont.mono(9))
                            .foregroundColor(InkColor.inkFaint)
                    }
                    .padding(.vertical, 2.5)
                }
            }
        }
    }

    // MARK: 指令构成

    private func instructionCard(_ advanced: AdvancedMachO) -> some View {
        FoldCard(title: "ARM64 指令构成", subtitle: "采样 \(advanced.instructionMix?.sampledCount ?? 0) 条", initiallyExpanded: false) {
            if let mix = advanced.instructionMix {
                Text("对 __text 段做等距采样，按常见编码模式分类；用于看代码风格，不是反汇编。")
                    .font(InkFont.body(9.2))
                    .foregroundColor(InkColor.inkFaint)
                    .fixedSize(horizontal: false, vertical: true)
                let total = max(1, mix.sampledCount)
                ForEach(mix.summaryLines.indices, id: \.self) { index in
                    let item = mix.summaryLines[index]
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(item.0)
                                .font(InkFont.label(9.8))
                                .foregroundColor(InkColor.inkSoft)
                            Spacer(minLength: 0)
                            Text("\(item.1) · \(Int(Double(item.1) / Double(total) * 100))%")
                                .font(InkFont.mono(8.8))
                                .foregroundColor(InkColor.inkFaint)
                        }
                        GeometryReader { proxy in
                            ZStack(alignment: .leading) {
                                Capsule().fill(InkColor.lineFaint.opacity(0.5))
                                Capsule()
                                    .fill(InkColor.cinnabar.opacity(0.55))
                                    .frame(width: max(1, proxy.size.width * CGFloat(item.1) / CGFloat(total)))
                            }
                        }
                        .frame(height: 4)
                    }
                    .padding(.vertical, 2)
                }
                Text("__text 共 \(Humanize.byteString(mix.totalTextBytes))")
                    .font(InkFont.body(9))
                    .foregroundColor(InkColor.inkFaint)
            } else {
                Text("没有找到 __text 段。")
                    .font(InkFont.body(10.5))
                    .foregroundColor(InkColor.inkFaint)
            }
        }
    }

    // MARK: 符号

    private func symbolsCard(_ advanced: AdvancedMachO) -> some View {
        FoldCard(title: "符号表", subtitle: advanced.truncatedSymbols ? "已截断显示" : "\(advanced.symbols.count) 条") {
            if !advanced.symbolTableAvailable {
                Text("这个二进制没有 LC_SYMTAB（常见于被 strip 过的发布包）。")
                    .font(InkFont.body(10.5))
                    .foregroundColor(InkColor.inkFaint)
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 10))
                        .foregroundColor(InkColor.inkFaint)
                    TextField("搜类名、方法名或关键字", text: $symbolQuery)
                        .font(InkFont.body(11))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 8).fill(InkColor.paperDeep.opacity(0.45)))

                Picker("筛选", selection: $symbolFilter) {
                    Text("全部").tag(0)
                    Text("导入").tag(1)
                    Text("导出").tag(2)
                    Text("Swift").tag(3)
                    Text("C++").tag(4)
                }
                .pickerStyle(.segmented)

                let filtered = filteredSymbols(advanced)
                if filtered.isEmpty {
                    Text("没有匹配的符号。")
                        .font(InkFont.body(10.2))
                        .foregroundColor(InkColor.inkFaint)
                } else {
                    ForEach(filtered.prefix(200)) { symbol in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(symbol.name)
                                .font(InkFont.mono(9))
                                .foregroundColor(symbol.kind == .imported ? InkColor.ochre : InkColor.inkSoft)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .textSelection(.enabled)
                            HStack(spacing: 6) {
                                Text(symbol.kind.rawValue)
                                    .font(InkFont.body(8.2))
                                    .foregroundColor(InkColor.inkFaint)
                                if !symbol.hint.isEmpty {
                                    Text(symbol.hint)
                                        .font(InkFont.body(8.2))
                                        .foregroundColor(InkColor.gold)
                                        .lineLimit(1)
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    if filtered.count > 200 {
                        Text("还有 \(filtered.count - 200) 条，缩小搜索范围再看。")
                            .font(InkFont.body(9))
                            .foregroundColor(InkColor.inkFaint)
                    }
                }
            }
        }
    }

    private func filteredSymbols(_ advanced: AdvancedMachO) -> [MachOSymbol] {
        let query = symbolQuery.trimmingCharacters(in: .whitespaces).lowercased()
        return advanced.symbols.filter { symbol in
            if symbolFilter == 1 && symbol.kind != .imported { return false }
            if symbolFilter == 2 && symbol.kind != .exported { return false }
            if symbolFilter == 3 && !symbol.isSwift { return false }
            if symbolFilter == 4 && !symbol.isCPlusPlus { return false }
            if query.isEmpty { return true }
            return symbol.name.lowercased().contains(query)
        }
    }

    // MARK: 依赖树

    private var dependencyCard: some View {
        FoldCard(title: "Framework 依赖树", subtitle: "\(model.dependencyForest.count) 个起点", initiallyExpanded: false) {
            if model.dependencyForest.isEmpty {
                Text("从「单包」选一个 IPA 后，这里会显示它加载了谁、谁在包内、谁缺失。")
                    .font(InkFont.body(10.2))
                    .foregroundColor(InkColor.inkFaint)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(model.dependencyForest) { node in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Image(systemName: "shippingbox")
                                .font(.system(size: 10))
                                .foregroundColor(InkColor.cinnabar)
                            Text(node.name)
                                .font(InkFont.mono(10))
                                .foregroundColor(InkColor.ink)
                                .lineLimit(1)
                        }
                        ForEach(node.children) { child in
                            HStack(spacing: 5) {
                                Text("└")
                                    .font(InkFont.mono(9))
                                    .foregroundColor(InkColor.line)
                                Text(child.name)
                                    .font(InkFont.mono(8.8))
                                    .foregroundColor(InkColor.inkSoft)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                                RiskPill(text: child.origin,
                                         color: child.origin == "缺失" ? InkColor.cinnabar
                                            : (child.origin == "包内" ? InkColor.jade : InkColor.inkFaint))
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private func shortName(_ path: String) -> String {
        let parts = path.components(separatedBy: "/")
        if parts.count >= 2 { return parts[parts.count - 2] + "/" + (parts.last ?? "") }
        return path
    }
}
