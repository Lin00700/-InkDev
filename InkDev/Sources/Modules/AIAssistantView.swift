import SwiftUI

// MARK: - 视图模型

enum AIContextKind: String, CaseIterable, Identifiable {
    case crash = "崩溃摘要"
    case macho = "Mach-O 结构"
    case signing = "签名状态"
    case deb = "DEB 脚本"
    case code = "Swift 示例"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .crash: return "stethoscope"
        case .macho: return "cpu"
        case .signing: return "checkmark.seal"
        case .deb: return "shippingbox"
        case .code: return "chevron.left.forwardslash.chevron.right"
        }
    }
}

final class AIAssistantModel: ObservableObject {
    @Published var config = AIConfig.load()
    @Published var keyInput = ""
    @Published var keyState = AIKeychain.masked(AIKeychain.load())
    @Published var prompt = ""
    @Published var response = ""
    @Published var isBusy = false
    @Published var errorMessage: String?
    @Published var statusMessage: String?
    @Published var contextTitle = ""
    @Published var showKeyField = false

    func saveConfig() {
        config.save()
        statusMessage = "接口设置已保存（Key 不在这里，单独存钥匙串）。"
    }

    func saveKey() {
        if AIKeychain.save(keyInput) {
            keyState = AIKeychain.masked(AIKeychain.load())
            keyInput = ""
            showKeyField = false
            statusMessage = "API Key 已保存到本机钥匙串。"
        } else {
            errorMessage = "钥匙串写入失败。"
        }
    }

    func deleteKey() {
        AIKeychain.delete()
        keyState = AIKeychain.masked(nil)
        statusMessage = "已删除保存的 API Key。"
    }

    func testConnection() {
        isBusy = true
        errorMessage = nil
        statusMessage = "正在请求 \(config.model)…"
        AIService.testConnection(config: config, apiKey: resolvedKey) { result in
            self.isBusy = false
            switch result {
            case .success(let text):
                self.statusMessage = "连通成功：\(text.prefix(40))"
            case .failure(let error):
                self.statusMessage = nil
                self.errorMessage = error.localizedDescription
            }
        }
    }

    var resolvedKey: String {
        let input = keyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if !input.isEmpty { return input }
        return AIKeychain.load() ?? ""
    }

    func send() {
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            errorMessage = "先写要问的内容，或点上面的上下文按钮自动填入。"
            return
        }
        isBusy = true
        errorMessage = nil
        response = ""
        statusMessage = "已发送，等待模型回复…"
        let messages = [AIMessage.system("你是一位资深 iOS 开发者，用简体中文、直接、具体地回答，优先给可执行步骤与代码示例。"),
                        AIMessage.user(text)]
        AIService.chat(messages: messages, config: config, apiKey: resolvedKey) { result in
            self.isBusy = false
            switch result {
            case .success(let reply):
                self.response = reply
                self.statusMessage = "已收到回复。"
            case .failure(let error):
                self.statusMessage = nil
                self.errorMessage = error.localizedDescription
            }
        }
    }

    func fill(_ kind: AIContextKind) {
        isBusy = true
        errorMessage = nil
        statusMessage = "正在整理\(kind.rawValue)…"
        DispatchQueue.global(qos: .userInitiated).async {
            var text: String? = nil
            var title = kind.rawValue
            switch kind {
            case .crash:
                if let url = SampleLibrary.crash, let raw = FileStore.text(url),
                   let report = CrashLogParser.parse(text: raw, fileName: url.lastPathComponent, fileSize: raw.utf8.count) {
                    text = AIPromptBuilder.crashPrompt(report, symbolicated: nil)
                    title = "崩溃摘要 · \(report.appName)"
                }
            case .macho:
                if let url = SampleLibrary.ipa, let data = FileStore.data(url), let archive = ZipArchive(data: data),
                   let analysis = IPAAnalyzer.analyze(url: url).analysis,
                   let binary = analysis.binaries.first,
                   let entry = archive.entry(named: binary.path),
                   let binaryData = archive.extract(entry),
                   let advanced = MachOAdvanced.analyze(data: binaryData, fileName: binary.path) {
                    text = AIPromptBuilder.machoPrompt(advanced)
                }
            case .signing:
                if let url = SampleLibrary.profile, let asset = SigningCenter.asset(fromProfile: url) {
                    text = AIPromptBuilder.signingPrompt(asset: asset)
                    title = "签名状态 · \(asset.displayName)"
                }
            case .deb:
                if let url = SampleLibrary.deb {
                    let scanned = DebScanner.scan(url: url)
                    if let result = scanned.result {
                        text = AIPromptBuilder.debPrompt(result)
                        title = "DEB 脚本 · \(result.control.package)"
                    }
                }
            case .code:
                text = AIPromptBuilder.sampleCodePrompt
                title = "Swift 示例"
            }
            DispatchQueue.main.async {
                self.isBusy = false
                if let text = text {
                    self.prompt = text
                    self.contextTitle = title
                    self.statusMessage = "已填入\(title)，可以直接发送或先改一改。"
                } else {
                    self.errorMessage = "没能整理出上下文：内置示例可能缺失。"
                }
            }
        }
    }

    func receive(_ payload: AIInbox.Payload) {
        prompt = payload.prompt
        contextTitle = payload.title
        statusMessage = "已接收「\(payload.title)」。"
        AIInbox.shared.consume(payload.id)
    }

    func clearConversation() {
        prompt = ""
        response = ""
        errorMessage = nil
        statusMessage = nil
        contextTitle = ""
    }
}

// MARK: - 页面

struct AIAssistantView: View {
    @StateObject private var model = AIAssistantModel()

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 14) {
                FeatureHeader(seal: "智",
                              title: "AI 技术诊断助手",
                              subtitle: "自带 OpenAI 兼容接口：只在点「测试 / 发送」时联网，Key 存本机钥匙串，离线模块零请求",
                              badge: "按需联网")
                StepGuideView(title: "配置一次，之后直接问", steps: [
                    "填接口地址（例如 https://api.openai.com/v1）、模型名，以及你的 API Key。",
                    "Key 只写入本机钥匙串；界面里只显示前后四位。",
                    "点上下文按钮填入崩溃 / Mach-O / 签名 / DEB 摘要，或直接写问题，然后点发送。"
                ], footNote: "除本页的「测试」与「发送」外，App 其它模块不会发起任何网络请求。")

                configCard
                contextCard

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "square.and.pencil")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(InkColor.cinnabar)
                        Text("问题 / 上下文")
                            .font(InkFont.heading(13.5))
                            .foregroundColor(InkColor.ink)
                        if !model.contextTitle.isEmpty {
                            ExpertBadge(text: model.contextTitle)
                        }
                        Spacer(minLength: 0)
                        Button("清空") { model.clearConversation() }
                            .font(InkFont.label(10))
                            .foregroundColor(InkColor.inkFaint)
                    }
                    TextEditor(text: $model.prompt)
                        .font(InkFont.body(11.5))
                        .frame(minHeight: 150)
                        .padding(6)
                        .background(RoundedRectangle(cornerRadius: 9).fill(InkColor.paperDeep.opacity(0.35)))
                        .overlay(RoundedRectangle(cornerRadius: 9).stroke(InkColor.lineFaint, lineWidth: 0.8))
                    HStack(spacing: 8) {
                        InkTapButton(title: model.isBusy ? "处理中…" : "发送", icon: "paperplane", filled: true) {
                            model.send()
                        }
                        Spacer(minLength: 0)
                        Text("\(model.prompt.count) 字")
                            .font(InkFont.body(9))
                            .foregroundColor(InkColor.inkFaint)
                    }
                }
                .inkCard()

                if let error = model.errorMessage {
                    InkNotice(level: .danger, text: error)
                }
                if let status = model.statusMessage {
                    InkNotice(level: .info, text: status)
                }

                if !model.response.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(InkColor.gold)
                            Text("回复")
                                .font(InkFont.heading(13.5))
                                .foregroundColor(InkColor.ink)
                            Spacer(minLength: 0)
                            Button {
                                UIPasteboard.general.string = model.response
                            } label: {
                                Label("复制", systemImage: "doc.on.doc")
                                    .font(InkFont.label(10))
                                    .foregroundColor(InkColor.cinnabar)
                            }
                            .buttonStyle(.plain)
                        }
                        Text(model.response)
                            .font(InkFont.body(11.5))
                            .foregroundColor(InkColor.inkSoft)
                            .lineSpacing(3)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .inkCard()
                }

                InkNotice(level: .warning, text: "AI 的回答可能不准确，涉及签名、越狱与系统权限的操作请先核对官方文档；不要把别人的 IPA 上传到你无法信任的模型服务。")
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 26)
        }
        .onAppear {
            if let payload = AIInbox.shared.pending {
                model.receive(payload)
            }
        }
        .onReceive(AIInbox.shared.$pending) { payload in
            if let payload = payload {
                model.receive(payload)
            }
        }
    }

    // MARK: 配置

    private var configCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                Image(systemName: "gearshape")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(InkColor.cinnabar)
                Text("接口设置")
                    .font(InkFont.heading(13.5))
                    .foregroundColor(InkColor.ink)
                Spacer(minLength: 0)
                RiskPill(text: model.keyState, color: model.keyState == "未保存" ? InkColor.ochre : InkColor.jade)
            }

            fieldRow(title: "Base URL", text: $model.config.baseURL, placeholder: "https://api.openai.com/v1")
            fieldRow(title: "模型", text: $model.config.model, placeholder: "gpt-4o-mini")

            HStack(spacing: 8) {
                Text("温度")
                    .font(InkFont.body(10.5))
                    .foregroundColor(InkColor.inkFaint)
                    .frame(width: 54, alignment: .leading)
                Slider(value: $model.config.temperature, in: 0...1, step: 0.1)
                    .tint(InkColor.cinnabar)
                Text(String(format: "%.1f", model.config.temperature))
                    .font(InkFont.mono(10))
                    .foregroundColor(InkColor.inkSoft)
            }

            HStack(spacing: 7) {
                if model.showKeyField {
                    SecureField("粘贴 API Key", text: $model.keyInput)
                        .font(InkFont.body(11))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(7)
                        .background(RoundedRectangle(cornerRadius: 7).fill(InkColor.paperDeep.opacity(0.4)))
                    InkTapButton(title: "保存 Key", icon: "key", filled: true) {
                        model.saveKey()
                    }
                } else {
                    InkTapButton(title: "填写 / 更换 Key", icon: "key") {
                        model.showKeyField = true
                    }
                    if model.keyState != "未保存" {
                        InkTapButton(title: "删除 Key", icon: "trash") {
                            model.deleteKey()
                        }
                    }
                }
                Spacer(minLength: 0)
            }

            HStack(spacing: 8) {
                InkTapButton(title: "保存设置", icon: "checkmark") { model.saveConfig() }
                InkTapButton(title: model.isBusy ? "请求中…" : "测试连通", icon: "bolt") { model.testConnection() }
                Spacer(minLength: 0)
            }
            Text("请求地址会自动补成 /v1/chat/completions；兼容 OpenAI 协议的服务（中转、Azure 网关、本地 Ollama 网关）都可以用。")
                .font(InkFont.body(8.8))
                .foregroundColor(InkColor.inkFaint)
                .fixedSize(horizontal: false, vertical: true)
        }
        .inkCard()
    }

    private func fieldRow(title: String, text: Binding<String>, placeholder: String) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(InkFont.body(10.5))
                .foregroundColor(InkColor.inkFaint)
                .frame(width: 54, alignment: .leading)
            TextField(placeholder, text: text)
                .font(InkFont.body(11))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(7)
                .background(RoundedRectangle(cornerRadius: 7).fill(InkColor.paperDeep.opacity(0.4)))
        }
    }

    // MARK: 上下文

    private var contextCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "tray.full")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(InkColor.cinnabar)
                Text("一键装入上下文")
                    .font(InkFont.heading(13.5))
                    .foregroundColor(InkColor.ink)
                Spacer(minLength: 0)
            }
            Text("用内置示例演示；其它模块里的「交给 AI」按钮会把真实结果送到这里。")
                .font(InkFont.body(9.2))
                .foregroundColor(InkColor.inkFaint)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 7) {
                ForEach(AIContextKind.allCases) { kind in
                    Button {
                        model.fill(kind)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: kind.icon)
                                .font(.system(size: 10.5, weight: .semibold))
                            Text(kind.rawValue)
                                .font(InkFont.label(10.5))
                                .lineLimit(1)
                        }
                        .foregroundColor(InkColor.gold)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(InkColor.gold.opacity(0.06))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(InkColor.gold.opacity(0.25), lineWidth: 0.7)))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .inkCard()
    }
}
