import SwiftUI

// MARK: - 视图模型

final class ConfigStudioModel: ObservableObject {
    @Published var document: ConfigDocument?
    @Published var entries: [ConfigEntry] = []
    @Published var isBusy = false
    @Published var errorMessage: String?
    @Published var statusMessage: String?
    @Published var batchFind = ""
    @Published var batchTo = ""
    @Published var validationIssues: [String] = []

    var dictionaryObject: [String: Any]? { document?.dictionary }

    func open(url: URL) {
        isBusy = true
        errorMessage = nil
        DispatchQueue.global(qos: .userInitiated).async {
            let result = ConfigEditor.open(url: url)
            DispatchQueue.main.async {
                self.isBusy = false
                if let document = result.document {
                    self.document = document
                    self.entries = ConfigEditor.entries(from: document.object)
                    self.statusMessage = "已打开 \(document.fileName)（\(document.sourceFormat.rawValue)）"
                    self.validate()
                } else {
                    self.errorMessage = result.error ?? "打开失败。"
                }
            }
        }
    }

    func loadSample() {
        guard let url = SampleLibrary.profilePlist else {
            errorMessage = "内置示例缺失。"
            return
        }
        open(url: url)
    }

    func applyEdits() {
        let result = ConfigEditor.dictionary(from: entries)
        errorMessage = nil
        if !result.errors.isEmpty {
            validationIssues = result.errors
        } else {
            validationIssues = []
        }
        guard let current = document else { return }
        let object: Any = result.dict
        document = ConfigDocument(fileName: current.fileName,
                                  sourceFormat: current.sourceFormat,
                                  object: object,
                                  fileSize: current.fileSize)
        statusMessage = "修改已应用到当前文档，导出才会写文件。"
        validate()
    }

    func addEntry() {
        let key = "NewKey\(entries.count + 1)"
        entries.append(ConfigEntry(key: key, type: .string, text: "", originalKey: "", originalText: "", originalType: .string))
    }

    func remove(at offsets: IndexSet) {
        entries.remove(atOffsets: offsets)
    }

    func reset() {
        guard let document = document else { return }
        entries = ConfigEditor.entries(from: document.object)
        validationIssues = []
        statusMessage = "已还原为打开时的内容。"
    }

    func applyBatchReplace() {
        guard !batchFind.isEmpty else {
            errorMessage = "先填要查找的文本。"
            return
        }
        let current = ConfigEditor.dictionary(from: entries).dict
        let result = ConfigEditor.replace(in: current, find: batchFind, replacement: batchTo)
        document = ConfigDocument(fileName: document?.fileName ?? "config",
                                  sourceFormat: document?.sourceFormat ?? .xmlPlist,
                                  object: result.object,
                                  fileSize: document?.fileSize ?? 0)
        entries = ConfigEditor.entries(from: result.object)
        statusMessage = "批量替换完成：共改动 \(result.count) 处。"
    }

    func export(_ format: ConfigFormat) {
        guard let document = document else { return }
        let current = ConfigEditor.dictionary(from: entries)
        if !current.errors.isEmpty { validationIssues = current.errors }
        let result = ConfigEditor.export(object: current.dict, to: format, fileName: document.fileName)
        if let url = result.url {
            statusMessage = "已导出：\(url.lastPathComponent)"
        } else {
            errorMessage = result.error ?? "导出失败。"
        }
    }

    func validate() {
        guard let document = document else { return }
        var issues: [String] = []
        let isInfoPlist = document.fileName.lowercased().contains("info.plist")
            || document.dictionary?["CFBundleURLTypes"] != nil
        let schemes = ConfigEditor.urlSchemes(in: document.object)
        if isInfoPlist {
            issues.append(contentsOf: ConfigEditor.schemeIssues(schemes))
        } else if !schemes.isEmpty {
            issues.append(contentsOf: ConfigEditor.schemeIssues(schemes))
        }
        validationIssues = issues
    }

    func clear() {
        document = nil
        entries = []
        statusMessage = nil
        errorMessage = nil
        validationIssues = []
    }
}

// MARK: - 页面

struct ConfigStudioView: View {
    @StateObject private var model = ConfigStudioModel()
    @State private var showJWT = false
    @State private var showCodec = false
    @State private var exportFormat = 0

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 14) {
                FeatureHeader(seal: "辑",
                              title: "配置文件高级编辑器",
                              subtitle: "Plist（XML / 二进制）与 JSON 互转、可视化键值编辑、Entitlements 对比、URL Scheme 检查、批量替换",
                              badge: "可视化")
                StepGuideView(title: "编辑流程", steps: [
                    "导入 .plist / .json / .entitlements；二进制 plist 也能读。",
                    "逐条改键名、类型与值；数组和字典用 JSON 文本编辑。",
                    "导出前先看校验提示；导出会写到「文件 → 我的 iPhone → 墨匠 → 墨匠导出」。"
                ])

                HStack(spacing: 8) {
                    SampleButton(title: "加载示例 plist", subtitle: "描述文件的 XML 版本") {
                        model.loadSample()
                    }
                    Spacer(minLength: 0)
                    FileImportButton(kind: .config, label: "导入配置") { url in
                        model.open(url: url)
                    }
                }

                if model.isBusy { BusyStrip(text: "正在解析配置…") }
                if let error = model.errorMessage { InkNotice(level: .danger, text: error) }
                if let status = model.statusMessage { InkNotice(level: .success, text: status) }

                if model.document != nil {
                    editorCard
                    batchCard
                    validateCard
                    exportCard
                } else if !model.isBusy {
                    InkEmptyState(icon: "doc.text", title: "还没有打开配置",
                                  message: "导入 Info.plist、Entitlements 或任意 JSON，开始可视化编辑。")
                }

                entitlementsCompareCard

                HStack(spacing: 8) {
                    InkTapButton(title: "JWT 解析", icon: "key.horizontal") { showJWT = true }
                    InkTapButton(title: "Base64 / Hex", icon: "number") { showCodec = true }
                    Spacer(minLength: 0)
                }

                GlossaryLink(detail: "bplist、Entitlements、URL Scheme、通配符 App ID…点开看")
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 26)
        }
        .sheet(isPresented: $showJWT) {
            NavigationStack {
                ScrollView { JWTToolView().padding(16) }
                    .background(PaperBackground())
                    .navigationTitle("JWT 解析")
                    .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("关闭") { showJWT = false } } }
            }
        }
        .sheet(isPresented: $showCodec) {
            NavigationStack {
                ScrollView { CodecToolView().padding(16) }
                    .background(PaperBackground())
                    .navigationTitle("Base64 / Hex")
                    .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("关闭") { showCodec = false } } }
            }
        }
    }

    // MARK: 编辑器

    private var editorCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                InkSectionTitle(title: model.document?.fileName ?? "配置", hint: model.document?.sourceFormat.rawValue)
                Spacer(minLength: 0)
                InkBadge(text: "\(model.entries.count) 键")
            }
            ForEach(model.entries.indices, id: \.self) { index in
                if index < model.entries.count {
                    let entry = model.entries[index]
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            TextField("键名", text: textBinding(index, \.key))
                                .font(InkFont.mono(10))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .padding(6)
                                .background(RoundedRectangle(cornerRadius: 6).fill(InkColor.paperDeep.opacity(0.4)))
                            Picker("类型", selection: typeBinding(index)) {
                                ForEach(ConfigValueType.allCases, id: \.self) { type in
                                    Text(type.rawValue).tag(type)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .tint(InkColor.cinnabar)
                        }
                        if entry.type == .boolean {
                            Toggle(isOn: Binding(
                                get: { index < model.entries.count ? model.entries[index].text.lowercased() == "true" : false },
                                set: { newValue in
                                    if index < model.entries.count {
                                        model.entries[index].text = newValue ? "true" : "false"
                                    }
                                }
                            )) {
                                Text(entry.text.lowercased() == "true" ? "true" : "false")
                                    .font(InkFont.mono(10))
                                    .foregroundColor(InkColor.inkSoft)
                            }
                            .tint(InkColor.cinnabar)
                        } else if entry.type == .array || entry.type == .dictionary {
                            TextEditor(text: textBinding(index, \.text))
                                .font(InkFont.mono(9.3))
                                .frame(minHeight: 70)
                                .padding(5)
                                .background(RoundedRectangle(cornerRadius: 6).fill(InkColor.paperDeep.opacity(0.35)))
                        } else {
                            TextField("值", text: textBinding(index, \.text))
                                .font(InkFont.mono(10))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .padding(6)
                                .background(RoundedRectangle(cornerRadius: 6).fill(InkColor.paperDeep.opacity(0.4)))
                        }
                    }
                    .padding(.vertical, 4)
                    InkDivider()
                }
            }

            HStack(spacing: 8) {
                InkTapButton(title: "新增键", icon: "plus") { model.addEntry() }
                InkTapButton(title: "应用修改", icon: "checkmark.seal", filled: true) { model.applyEdits() }
                InkTapButton(title: "还原", icon: "arrow.uturn.backward") { model.reset() }
                Spacer(minLength: 0)
            }
        }
        .inkCard()
    }

    private func textBinding(_ index: Int, _ keyPath: WritableKeyPath<ConfigEntry, String>) -> Binding<String> {
        return Binding(
            get: { index < model.entries.count ? model.entries[index][keyPath: keyPath] : "" },
            set: { newValue in
                if index < model.entries.count {
                    model.entries[index][keyPath: keyPath] = newValue
                }
            }
        )
    }

    private func typeBinding(_ index: Int) -> Binding<ConfigValueType> {
        return Binding(
            get: { index < model.entries.count ? model.entries[index].type : .string },
            set: { newValue in
                if index < model.entries.count {
                    model.entries[index].type = newValue
                }
            }
        )
    }

    // MARK: 批量替换

    private var batchCard: some View {
        FoldCard(title: "批量键值替换", subtitle: "递归处理所有字符串", initiallyExpanded: false) {
            HStack(spacing: 6) {
                TextField("查找", text: $model.batchFind)
                    .font(InkFont.body(10.5))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(7)
                    .background(RoundedRectangle(cornerRadius: 7).fill(InkColor.paperDeep.opacity(0.4)))
                TextField("替换为", text: $model.batchTo)
                    .font(InkFont.body(10.5))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(7)
                    .background(RoundedRectangle(cornerRadius: 7).fill(InkColor.paperDeep.opacity(0.4)))
            }
            HStack {
                InkTapButton(title: "执行替换", icon: "arrow.2.squarepath") { model.applyBatchReplace() }
                Spacer(minLength: 0)
            }
        }
    }

    // MARK: 校验

    private var validateCard: some View {
        FoldCard(title: "格式与 URL Scheme 检查", subtitle: model.validationIssues.isEmpty ? "通过" : "\(model.validationIssues.count) 条提示") {
            if model.validationIssues.isEmpty {
                InkNotice(level: .success, text: "格式合法，URL Scheme 没有发现明显问题。")
            } else {
                ForEach(model.validationIssues, id: \.self) { issue in
                    InkNotice(level: .warning, text: issue)
                }
            }
            let schemes = ConfigEditor.urlSchemes(in: model.document?.object ?? [:])
            if !schemes.isEmpty {
                Text("已注册：" + schemes.joined(separator: " / "))
                    .font(InkFont.mono(9.5))
                    .foregroundColor(InkColor.inkSoft)
            }
        }
    }

    // MARK: 导出

    private var exportCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            InkSectionTitle(title: "导出", hint: "写入墨匠导出目录")
            Picker("格式", selection: $exportFormat) {
                Text("XML plist").tag(0)
                Text("二进制 plist").tag(1)
                Text("JSON").tag(2)
            }
            .pickerStyle(.segmented)
            HStack(spacing: 8) {
                InkTapButton(title: "导出文件", icon: "square.and.arrow.up", filled: true) {
                    switch exportFormat {
                    case 1: model.export(.binaryPlist)
                    case 2: model.export(.json)
                    default: model.export(.xmlPlist)
                    }
                }
                Spacer(minLength: 0)
                Text("在「文件」App → 我的 iPhone → 墨匠 → 墨匠导出 里取")
                    .font(InkFont.body(8.8))
                    .foregroundColor(InkColor.inkFaint)
            }
        }
        .inkCard()
    }

    // MARK: Entitlements 对比

    private var entitlementsCompareCard: some View {
        EntitlementsCompareCard()
    }
}

// MARK: - Entitlements 对比（独立小组件）

struct EntitlementsCompareCard: View {
    @State private var left: [String: Any] = [:]
    @State private var right: [String: Any] = [:]
    @State private var leftName = ""
    @State private var rightName = ""
    @State private var errorMessage: String?

    var body: some View {
        FoldCard(title: "Entitlements 对比", subtitle: "两份权限并排", initiallyExpanded: false) {
            HStack(spacing: 8) {
                compareSlot(title: leftName.isEmpty ? "左：未导入" : "左：" + leftName, accent: InkColor.inkSoft) { url in
                    load(url: url, isLeft: true)
                }
                compareSlot(title: rightName.isEmpty ? "右：未导入" : "右：" + rightName, accent: InkColor.cinnabar) { url in
                    load(url: url, isLeft: false)
                }
            }
            if let errorMessage = errorMessage {
                InkNotice(level: .danger, text: errorMessage)
            }
            let rows = ConfigEditor.diffEntitlements(left: left, right: right)
            if left.isEmpty && right.isEmpty {
                Text("分别导入两份 .entitlements / 描述文件 / plist，就能看到权限增减与值变化。")
                    .font(InkFont.body(9.8))
                    .foregroundColor(InkColor.inkFaint)
            } else if rows.isEmpty {
                InkNotice(level: .success, text: "两份权限完全一致。")
            } else {
                ForEach(rows) { row in
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 5) {
                            RiskPill(text: row.change.rawValue,
                                     color: row.change == .added ? InkColor.jade
                                        : (row.change == .removed ? InkColor.cinnabar : InkColor.ochre))
                            Text(row.key)
                                .font(InkFont.mono(8.8))
                                .foregroundColor(InkColor.ink)
                                .lineLimit(2)
                        }
                        Text(row.left + "  →  " + row.right)
                            .font(InkFont.mono(8.2))
                            .foregroundColor(InkColor.inkFaint)
                            .lineLimit(2)
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    private func compareSlot(title: String, accent: Color, onPick: @escaping (URL) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(InkFont.label(9.5))
                .foregroundColor(accent)
                .lineLimit(1)
            FileImportButton(kind: .config, label: "导入", systemImage: "plus", accent: accent) { url in
                onPick(url)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func load(url: URL, isLeft: Bool) {
        let result = ConfigEditor.open(url: url)
        guard let document = result.document else {
            errorMessage = result.error ?? "解析失败。"
            return
        }
        var dict: [String: Any] = [:]
        if let root = document.dictionary {
            dict = root
        } else if let profile = ProvisioningParser.parse(data: FileStore.data(url) ?? Data(), fileName: url.lastPathComponent) {
            dict = profile.entitlements
        }
        if dict.isEmpty {
            errorMessage = "这个文件里没有顶层字典，无法对比。"
            return
        }
        if isLeft {
            left = dict
            leftName = url.lastPathComponent
        } else {
            right = dict
            rightName = url.lastPathComponent
        }
        errorMessage = nil
    }
}
