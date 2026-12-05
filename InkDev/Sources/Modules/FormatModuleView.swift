import SwiftUI

// MARK: - 格式工坊主页面

struct FormatLegacyView: View {
    enum Tab: String, CaseIterable, Identifiable {
        case plist = "Plist"
        case jwt = "JWT"
        case codec = "编码"
        case symbols = "图标"
        case scheme = "跳转"
        case font = "字体"
        case screen = "屏幕"
        case haptic = "震动"

        var id: String { rawValue }

        var icon: String {
            switch self {
            case .plist: return "doc.text"
            case .jwt: return "key.horizontal"
            case .codec: return "number"
            case .symbols: return "square.grid.2x2"
            case .scheme: return "arrow.up.right.square"
            case .font: return "textformat"
            case .screen: return "rectangle.dashed"
            case .haptic: return "waveform"
            }
        }
    }

    @State private var tab: Tab = .plist

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 14) {
                InkPageHeader(title: "格式工坊 & 真机实验室",
                              subtitle: "Plist / JWT / 编码互转，加上字体、图标、跳转、屏幕与震动的真机实测",
                              seal: "工")
                StepGuideView(steps: steps, footNote: footNote)
                tabBar
                switch tab {
                case .plist: PlistToolView()
                case .jwt: JWTToolView()
                case .codec: CodecToolView()
                case .symbols: SymbolBrowserView()
                case .scheme: SchemeTesterView()
                case .font: FontLabView()
                case .screen: ScreenLabView()
                case .haptic: HapticLabView()
                }
                GlossaryLink(detail: "bplist、JWT、Base64URL、PostScript 名、SafeArea…")
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 26)
        }
        .onReceive(InkImportRouter.shared.$pending) { request in
            guard let request = request else { return }
            switch request.kind {
            case .plist:
                if tab != .plist { tab = .plist }
            case .font:
                if tab != .font { tab = .font }
            default:
                break
            }
        }
    }

    private var tabBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(Tab.allCases) { item in
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) { tab = item }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: item.icon)
                                .font(.system(size: 10, weight: .medium))
                            Text(item.rawValue)
                                .font(InkFont.label(11))
                        }
                        .foregroundColor(tab == item ? InkColor.paper : InkColor.inkSoft)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(tab == item ? InkColor.ink.opacity(0.88) : InkColor.paperRaised)
                                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(InkColor.line.opacity(tab == item ? 0 : 0.8), lineWidth: 0.8))
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 1)
        }
    }

    private var steps: [String] {
        switch tab {
        case .plist:
            return ["导入 .plist：App 包里的 Info.plist、导出的配置都能读。",
                    "自动识别二进制 bplist 还是 XML，并转成可读 JSON。",
                    "改完 JSON 再转回 XML / 二进制，导出到「文件」App 用。"]
        case .jwt:
            return ["从抓包或日志里复制一串 aaa.bbb.ccc 的 JWT。",
                    "粘贴到下面，本机拆出头和载荷（不验证签名）。",
                    "看 exp / iat 判断过期时间，字段里的人话解释随手点。"]
        case .codec:
            return ["选择要用的工具：Base64 / Hex / SHA-256 / UUID。",
                    "粘贴或输入原文，点执行。",
                    "结果可一键复制，全过程离线。"]
        case .symbols:
            return ["搜索你想要的图标含义，例如「印章」「网络」。",
                    "点图标复制精确的 SF Symbol 名称。",
                    "回到代码里写 Image(systemName: 名字) 即可。"]
        case .scheme:
            return ["输入一个 URL Scheme，例如 shortcuts:// 或 app-settings:。",
                    "点「测试拉起」，系统会尝试打开对应 App。",
                    "历史记录会留下每次结果，失败的说明没有 App 注册它。"]
        case .font:
            return ["导入 .ttf / .otf 字体文件。",
                    "本工具会注册到当前进程并读出 PostScript 名。",
                    "下方用三种字号真实渲染，确认字形和中文覆盖。"]
        case .screen:
            return ["打开页面即读取当前机型的屏幕点 / 像素 / 倍率。",
                    "看安全区示意图：刘海、灵动岛、底部横条各占多少。",
                    "写布局时用这些数值对齐，不用猜。"]
        case .haptic:
            return ["选一个节奏，例如「心跳」或「机关枪」。",
                    "点播放，手机会按强度和锐度真实震动。",
                    "对照波形图理解 CoreHaptics 的事件排布方式。"]
        }
    }

    private var footNote: String {
        switch tab {
        case .plist: return "二进制 plist 在文本编辑器里是乱码，不要手改；用这里转成 XML 再编辑。"
        case .jwt: return "JWT 只做本地拆解，验证签名需要服务端密钥，这里不做。"
        case .codec: return "编码不是加密：Base64 谁都能解开，别用它藏密码。"
        case .symbols: return "图标名区分大小写，且不同系统版本可用的名字不同。"
        case .scheme: return "iOS 不允许 App 静默打开别的 App，系统可能会先弹确认。"
        case .font: return "系统只允许注册当前进程内使用的字体，重启 App 后需重新导入。"
        case .screen: return "数值来自当前窗口；旋转屏幕或分屏后会变化。"
        case .haptic: return "iPad 与模拟器没有 Taptic 马达，只能看到界面，不会震动。"
        }
    }
}

// MARK: - Plist 互转

struct PlistToolView: View {
    @State private var jsonText = ""
    @State private var formatLabel = "尚未导入"
    @State private var message = ""
    @State private var messageLevel: InkNotice.Level = .info
    @State private var exportURL: URL?
    @State private var showShare = false
    @State private var sourceName = ""

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                SampleButton(title: "加载示例 plist", subtitle: "二进制格式，含日期与证书数据") {
                    loadSample()
                }
                Spacer(minLength: 0)
                FileImportButton(kind: .plist, label: "导入 plist") { url in
                    load(url: url)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    InkBadge(text: formatLabel, color: InkColor.gold)
                    if !sourceName.isEmpty {
                        Text(sourceName)
                            .font(InkFont.mono(9))
                            .foregroundColor(InkColor.inkFaint)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                Text("可编辑的 JSON")
                    .font(InkFont.label(11))
                    .foregroundColor(InkColor.inkFaint)
                TextEditor(text: $jsonText)
                    .font(InkFont.mono(10.5))
                    .foregroundColor(InkColor.inkSoft)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 220)
                    .padding(8)
                    .background(
                        RoundedRectangle(cornerRadius: 9)
                            .fill(InkColor.paperDeep.opacity(0.35))
                            .overlay(RoundedRectangle(cornerRadius: 9).stroke(InkColor.lineFaint, lineWidth: 0.7))
                    )
                Text("二进制数据会以 {\"__data__\": \"Base64…\"} 表示；日期用 {\"__date__\": \"ISO8601\"} 表示，转回 plist 时会自动还原。")
                    .font(InkFont.body(9.3))
                    .foregroundColor(InkColor.inkFaint)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    InkTapButton(title: "转为 XML", icon: "chevron.left.forwardslash.chevron.right") {
                        convert(binary: false)
                    }
                    InkTapButton(title: "转为二进制", icon: "square.stack.3d.down.right") {
                        convert(binary: true)
                    }
                    Spacer(minLength: 0)
                }
            }
            .inkCard()

            if !message.isEmpty {
                InkNotice(level: messageLevel, text: message)
            }

            if let url = exportURL {
                HStack(spacing: 8) {
                    Text("已导出：" + url.lastPathComponent)
                        .font(InkFont.body(10.5))
                        .foregroundColor(InkColor.jade)
                    Spacer(minLength: 0)
                    InkTapButton(title: "分享文件", icon: "square.and.arrow.up") {
                        showShare = true
                    }
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 9).fill(InkColor.jade.opacity(0.06)))
            }

            HStack {
                TermChipKey(key: "bplist")
                TermChipKey(key: "xml-plist")
                Spacer(minLength: 0)
            }
        }
        .sheet(isPresented: $showShare) {
            if let url = exportURL {
                ActivityView(items: [url])
            }
        }
        .onAppear { consumeExternalImport() }
        .onReceive(InkImportRouter.shared.$pending) { _ in consumeExternalImport() }
    }

    /// 从外部打开的 .plist
    private func consumeExternalImport() {
        guard let request = InkImportRouter.shared.pending, request.kind == .plist else { return }
        InkImportRouter.shared.consume(request)
        load(url: request.url)
    }

    private func loadSample() {
        guard let url = SampleLibrary.profilePlist else {
            message = "示例文件缺失。"
            messageLevel = .danger
            return
        }
        load(url: url)
    }

    private func load(url: URL) {
        guard let data = FileStore.data(url) else {
            message = "读不到文件。"
            messageLevel = .danger
            return
        }
        let result = FormatTool.jsonFromPlist(data)
        formatLabel = result.format
        sourceName = url.lastPathComponent
        if let json = result.json {
            jsonText = json
            message = "已转成可读 JSON，改完可以再转回 plist。"
            messageLevel = .success
        } else {
            jsonText = ""
            message = result.error ?? "无法转换。"
            messageLevel = .danger
        }
        exportURL = nil
    }

    private func convert(binary: Bool) {
        let result = FormatTool.plistDataFromJSON(jsonText, binary: binary)
        guard let data = result.data else {
            message = result.error ?? "转换失败。"
            messageLevel = .danger
            return
        }
        let name = binary ? "转换结果-binary.plist" : "转换结果-xml.plist"
        if let url = FileStore.writeExport(name: name, data: data) {
            exportURL = url
            formatLabel = binary ? "二进制 plist（bplist）" : "XML plist"
            message = "转换成功，共 \(data.count) 字节，已写入「文件 → 我的 iPhone → 墨匠 → 墨匠导出」。"
            messageLevel = .success
        } else {
            message = "写入失败，检查存储空间。"
            messageLevel = .danger
        }
    }
}

// MARK: - JWT

struct JWTToolView: View {
    @State private var input = ""
    @State private var token: JWTToken?
    @State private var errorMessage = ""

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                SampleButton(title: "加载示例 JWT", subtitle: "HS256，带过期时间") {
                    input = SampleLibrary.jwt
                    parse()
                }
                Spacer(minLength: 0)
                InkTapButton(title: "粘贴", icon: "doc.on.clipboard") {
                    if let text = UIPasteboard.general.string {
                        input = text
                        parse()
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("JWT 原文")
                    .font(InkFont.label(11))
                    .foregroundColor(InkColor.inkFaint)
                TextEditor(text: $input)
                    .font(InkFont.mono(10))
                    .foregroundColor(InkColor.inkSoft)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 100)
                    .padding(8)
                    .background(
                        RoundedRectangle(cornerRadius: 9)
                            .fill(InkColor.paperDeep.opacity(0.35))
                            .overlay(RoundedRectangle(cornerRadius: 9).stroke(InkColor.lineFaint, lineWidth: 0.7))
                    )
                HStack {
                    InkTapButton(title: "拆解", icon: "scissors", filled: true) { parse() }
                    InkTapButton(title: "清空") {
                        input = ""
                        token = nil
                        errorMessage = ""
                    }
                    Spacer(minLength: 0)
                }
            }
            .inkCard()

            if !errorMessage.isEmpty {
                InkNotice(level: .danger, text: errorMessage)
            }

            if let token = token {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        InkBadge(text: "alg " + token.algorithm, color: InkColor.cinnabar)
                        InkBadge(text: "typ " + token.type)
                        InkBadge(text: "\(token.segments) 段")
                        Spacer(minLength: 0)
                    }
                    if let expires = token.expiresAt {
                        HStack(spacing: 6) {
                            Image(systemName: token.isExpired ? "xmark.circle" : "checkmark.circle")
                                .foregroundColor(token.isExpired ? InkColor.cinnabar : InkColor.jade)
                            Text(token.isExpired ? "已过期（\(Humanize.date(expires))）" : "有效至 \(Humanize.date(expires))")
                                .font(InkFont.body(11.5))
                                .foregroundColor(token.isExpired ? InkColor.cinnabar : InkColor.jade)
                            Spacer(minLength: 0)
                        }
                    }
                    if let issued = token.issuedAt {
                        InkInfoRow(key: "签发时间", value: Humanize.date(issued))
                    }
                    if let nbf = token.notBefore {
                        InkInfoRow(key: "生效时间", value: Humanize.date(nbf))
                    }
                }
                .inkCard()

                FoldCard(title: "Header", subtitle: "算法与类型") {
                    InkCodeBlock(text: token.headerJSON, maxHeight: 140)
                }
                FoldCard(title: "Payload", subtitle: "明文声明，别放敏感信息") {
                    InkCodeBlock(text: token.payloadJSON, maxHeight: 220)
                }
                FoldCard(title: "Signature", subtitle: "十六进制", initiallyExpanded: false) {
                    InkCodeBlock(text: token.signatureHex, maxHeight: 100)
                }

                VStack(alignment: .leading, spacing: 6) {
                    InkSectionTitle(title: "为什么不能只看载荷")
                    ForEach(token.notes.indices, id: \.self) { index in
                        HStack(alignment: .top, spacing: 6) {
                            Text("·").foregroundColor(InkColor.cinnabar)
                            Text(token.notes[index])
                                .font(InkFont.body(11))
                                .foregroundColor(InkColor.inkSoft)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .inkCard()

                HStack {
                    TermChipKey(key: "jwt")
                    TermChipKey(key: "base64url")
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private func parse() {
        errorMessage = ""
        if let parsed = JWTParser.parse(input) {
            token = parsed
        } else {
            token = nil
            errorMessage = "拆不开：JWT 至少要有「头.载荷」两段，且每段是 Base64URL。"
        }
    }
}

// MARK: - 编码工具

struct CodecToolView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case base64 = "Base64"
        case hex = "Hex"
        case url = "URL"
        case sha = "SHA-256"
        case uuid = "UUID"
        var id: String { rawValue }
    }

    @State private var mode: Mode = .base64
    @State private var direction = 0   // 0 编码 / 1 解码
    @State private var input = ""
    @State private var output = ""
    @State private var message = ""

    var body: some View {
        VStack(spacing: 12) {
            Picker("工具", selection: $mode) {
                ForEach(Mode.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: mode) { newValue in
                if newValue == .uuid { output = ""; message = "点「生成」创建一个新的 UUID。" }
                else { message = "" }
            }

            if mode == .base64 || mode == .hex || mode == .url {
                Picker("方向", selection: $direction) {
                    Text("编码").tag(0)
                    Text("解码").tag(1)
                }
                .pickerStyle(.segmented)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(mode == .uuid ? "备注（可选）" : "输入")
                    .font(InkFont.label(11))
                    .foregroundColor(InkColor.inkFaint)
                TextEditor(text: $input)
                    .font(InkFont.mono(10.5))
                    .foregroundColor(InkColor.inkSoft)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 90)
                    .padding(8)
                    .background(
                        RoundedRectangle(cornerRadius: 9)
                            .fill(InkColor.paperDeep.opacity(0.35))
                            .overlay(RoundedRectangle(cornerRadius: 9).stroke(InkColor.lineFaint, lineWidth: 0.7))
                    )
                HStack {
                    InkTapButton(title: mode == .uuid ? "生成" : "执行", icon: mode == .uuid ? "wand.and.stars" : "play", filled: true) {
                        run()
                    }
                    InkTapButton(title: "交换", icon: "arrow.up.arrow.down") {
                        let old = output
                        output = input
                        input = old
                    }
                    Spacer(minLength: 0)
                }
            }
            .inkCard()

            if !message.isEmpty {
                InkNotice(level: .info, text: message)
            }

            if !output.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("结果")
                            .font(InkFont.label(11))
                            .foregroundColor(InkColor.inkFaint)
                        Spacer(minLength: 0)
                        Button {
                            UIPasteboard.general.string = output
                            message = "已复制到剪贴板。"
                        } label: {
                            Label("复制", systemImage: "doc.on.doc")
                                .font(InkFont.label(10.5))
                                .foregroundColor(InkColor.cinnabar)
                        }
                        .buttonStyle(.plain)
                    }
                    Text(output)
                        .font(InkFont.mono(11))
                        .foregroundColor(InkColor.ink)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .inkCard()
            }

            HStack {
                TermChipKey(key: "sha256")
                TermChipKey(key: "base64url")
                Spacer(minLength: 0)
            }
        }
    }

    private func run() {
        message = ""
        switch mode {
        case .base64:
            if direction == 0 {
                output = Data(input.utf8).base64EncodedString()
                message = "已按标准 Base64 编码（含 = 补位）。"
            } else {
                if let data = Base64Tool.decode(input), let text = String(data: data, encoding: .utf8) {
                    output = text
                    message = "已解码 \(data.count) 字节。"
                } else {
                    output = ""
                    message = "解不开：不是合法的 Base64，或解码后不是 UTF-8 文本。"
                }
            }
        case .hex:
            if direction == 0 {
                output = Data(input.utf8).map { String(format: "%02X", $0) }.joined()
                message = "已转成十六进制。"
            } else {
                if let data = HexTool.decode(input), let text = String(data: data, encoding: .utf8) {
                    output = text
                    message = "已解码 \(data.count) 字节。"
                } else {
                    output = ""
                    message = "解不开：十六进制位数应为偶数，且解码后是 UTF-8。"
                }
            }
        case .url:
            if direction == 0 {
                output = input.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? input
                message = "按 URL 查询参数规则编码（保留 & = 等分隔符）。"
            } else {
                output = input.removingPercentEncoding ?? input
                message = "已做百分号解码。"
            }
        case .sha:
            output = Data(input.utf8).sha256Hex()
            message = "对输入文本做 SHA-256，得到 64 位十六进制指纹。"
        case .uuid:
            output = UUID().uuidString
            message = "新生成的 UUID（v4 随机）。"
        }
    }
}
