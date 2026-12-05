import Foundation
import Security

// MARK: - 配置

struct AIConfig: Codable {
    var baseURL: String
    var model: String
    var temperature: Double

    static let `default` = AIConfig(baseURL: "https://api.openai.com/v1",
                                    model: "gpt-4o-mini",
                                    temperature: 0.3)

    static func load() -> AIConfig {
        guard let data = UserDefaults.standard.data(forKey: "ai.config"),
              let config = try? JSONDecoder().decode(AIConfig.self, from: data) else {
            return .default
        }
        return config
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: "ai.config")
        }
    }

    /// 把用户填的地址补成 /v1/chat/completions
    var chatCompletionsURL: URL? {
        var base = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if base.isEmpty { return nil }
        while base.hasSuffix("/") { base.removeLast() }
        if base.hasSuffix("/chat/completions") {
            return URL(string: base)
        }
        if base.hasSuffix("/v1") {
            return URL(string: base + "/chat/completions")
        }
        if base.hasSuffix("/v1beta") {
            return URL(string: base + "/chat/completions")
        }
        return URL(string: base + "/v1/chat/completions")
    }
}

// MARK: - 钥匙串

enum AIKeychain {
    private static let service = "com.lin.inkdev.ai"
    private static let account = "api-key"

    static func save(_ key: String) -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            delete()
            return true
        }
        guard let data = trimmed.data(using: .utf8) else { return false }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecSuccess { return true }
        if status != errSecItemNotFound {
            // 某些属性（如可访问性）不允许直接更新：删掉旧条目再写入
            SecItemDelete(query as CFDictionary)
        }
        var newQuery = query
        newQuery.merge(attributes) { _, new in new }
        return SecItemAdd(newQuery as CFDictionary, nil) == errSecSuccess
    }

    static func load() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let text = String(data: data, encoding: .utf8) else { return nil }
        return text
    }

    static func delete() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }

    static func masked(_ key: String?) -> String {
        guard let key = key, !key.isEmpty else { return "未保存" }
        if key.count <= 8 { return "已保存（\(key.count) 位）" }
        return "已保存（\(key.prefix(4))…\(key.suffix(4))）"
    }
}

// MARK: - 消息

struct AIMessage: Codable {
    let role: String
    let content: String

    static func user(_ text: String) -> AIMessage { AIMessage(role: "user", content: text) }
    static func system(_ text: String) -> AIMessage { AIMessage(role: "system", content: text) }
}

enum AIServiceError: LocalizedError {
    case notConfigured(String)
    case badURL(String)
    case network(String)
    case server(Int, String)
    case emptyReply

    var errorDescription: String? {
        switch self {
        case .notConfigured(let detail): return detail
        case .badURL(let text): return "接口地址不合法：\(text)"
        case .network(let text): return "网络请求失败：\(text)"
        case .server(let code, let message): return "服务端返回 \(code)：\(message)"
        case .emptyReply: return "服务端没有返回内容。"
        }
    }
}

// MARK: - AI 服务（只在用户点「发送 / 测试」时发起请求）

enum AIService {

    static func chat(messages: [AIMessage],
                     config: AIConfig,
                     apiKey: String,
                     completion: @escaping (Result<String, Error>) -> Void) {
        guard let url = config.chatCompletionsURL else {
            completion(.failure(AIServiceError.notConfigured("请先填写接口地址，例如 https://api.openai.com/v1。")))
            return
        }
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            completion(.failure(AIServiceError.notConfigured("还没有保存 API Key。Key 只存在本机钥匙串，不会上传到别处。")))
            return
        }
        let model = config.model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.isEmpty else {
            completion(.failure(AIServiceError.notConfigured("请填写模型名，例如 gpt-4o-mini。")))
            return
        }

        var payload: [String: Any] = [
            "model": model,
            "messages": messages.map { ["role": $0.role, "content": $0.content] },
            "temperature": config.temperature,
            "stream": false
        ]
        if url.host?.contains("anthropic") == true {
            payload["max_tokens"] = 2048
        }

        guard let body = try? JSONSerialization.data(withJSONObject: payload) else {
            completion(.failure(AIServiceError.network("请求体编码失败。")))
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 90
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        request.httpBody = body

        URLSession.shared.dataTask(with: request) { data, response, error in
            DispatchQueue.main.async {
                if let error = error {
                    completion(.failure(AIServiceError.network(error.localizedDescription)))
                    return
                }
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard let data = data else {
                    completion(.failure(AIServiceError.emptyReply))
                    return
                }
                if status >= 400 {
                    let message = parseErrorMessage(data) ?? String(data: data, encoding: .utf8) ?? "无响应体"
                    completion(.failure(AIServiceError.server(status, String(message.prefix(400)))))
                    return
                }
                guard let text = parseContent(data), !text.isEmpty else {
                    let raw = String(data: data, encoding: .utf8) ?? ""
                    completion(.failure(AIServiceError.server(status, "无法从响应里读出 choices[0].message.content：\(raw.prefix(300))")))
                    return
                }
                completion(.success(text))
            }
        }.resume()
    }

    static func testConnection(config: AIConfig,
                               apiKey: String,
                               completion: @escaping (Result<String, Error>) -> Void) {
        let messages = [AIMessage.system("你是连通性测试，只回复「连通」两个字。"),
                        AIMessage.user("请回复：连通")]
        chat(messages: messages, config: config, apiKey: apiKey, completion: completion)
    }

    private static func parseContent(_ data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = object["choices"] as? [[String: Any]],
              let first = choices.first else { return nil }
        if let message = first["message"] as? [String: Any] {
            if let content = message["content"] as? String { return content }
            // 部分兼容服务返回分段数组
            if let parts = message["content"] as? [[String: Any]] {
                let text = parts.compactMap { $0["text"] as? String }.joined()
                if !text.isEmpty { return text }
            }
        }
        if let text = first["text"] as? String { return text }
        return nil
    }

    private static func parseErrorMessage(_ data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if let error = object["error"] as? [String: Any] {
            return (error["message"] as? String) ?? (error["type"] as? String)
        }
        if let message = object["message"] as? String { return message }
        return nil
    }
}

// MARK: - 上下文拼装

enum AIPromptBuilder {

    static func crashPrompt(_ report: CrashReport, symbolicated: SymbolicatedCrash?) -> String {
        var lines: [String] = []
        lines.append("请用简体中文解释这次 iOS 崩溃，并按「最可能的原因 → 如何验证 → 修复示例」回答。")
        lines.append("")
        lines.append("App：\(report.appName) \(report.appVersion) (\(report.buildVersion))")
        lines.append("系统：\(report.osVersion) · 机型 \(report.deviceModel)")
        lines.append("异常：\(report.exceptionType) \(report.exceptionSubtype)")
        lines.append("信号：\(report.signal) · 终止：\(report.termination) · 代码：\(report.exceptionCodes)")
        lines.append("系统判读：" + report.diagnosis.joined(separator: " "))
        if let symbolicated = symbolicated,
           let thread = symbolicated.threads.first(where: { $0.isTriggered }) ?? symbolicated.threads.first {
            lines.append("")
            lines.append("崩溃线程 \(thread.index) 调用栈：")
            for frame in thread.frames.prefix(15) {
                lines.append("\(frame.index). \(frame.imageName) · \(frame.resolvedSymbol ?? frame.originalSymbol) \(frame.offsetText)")
            }
        } else if let thread = report.triggeredThread {
            lines.append("")
            lines.append("崩溃线程 \(thread.index) 调用栈：")
            for frame in thread.frames.prefix(15) {
                lines.append("\(frame.index). \(frame.imageName) · \(frame.symbol) \(frame.offset)")
            }
        }
        lines.append("")
        lines.append("请给出可直接照做的下一步，不要泛泛而谈。")
        return lines.joined(separator: "\n")
    }

    static func machoPrompt(_ macho: AdvancedMachO) -> String {
        var lines: [String] = []
        lines.append("请用简体中文解释这个 Mach-O 的结构特点，并指出自签 / 重签时可能踩的坑。")
        lines.append("")
        lines.append("架构：\(macho.archName) · 类型：\(macho.fileTypeName) · 大小：\(Humanize.byteString(UInt64(macho.fileSize)))")
        lines.append("加载命令：\(macho.commands.count) 条")
        for command in macho.commands.filter({ $0.name.contains("DYLIB") || $0.name.contains("RPATH") || $0.name == "LC_BUILD_VERSION" || $0.name == "LC_ENCRYPTION_INFO_64" }).prefix(10) {
            lines.append("- \(command.name)：\(command.summary)")
        }
        lines.append("符号：导出 \(macho.definedCount) · 导入 \(macho.undefinedCount)")
        if let mix = macho.instructionMix {
            lines.append("指令采样：调用 \(mix.calls) / 跳转 \(mix.branches) / 访存 \(mix.loadsStores) / 其他 \(mix.other)")
        }
        return lines.joined(separator: "\n")
    }

    static func signingPrompt(asset: SigningAsset) -> String {
        var lines: [String] = []
        lines.append("请用简体中文说明这份 iOS 签名材料的状态、能否用于自签，以及需要注意什么。")
        lines.append("")
        lines.append("类型：\(asset.kind.rawValue)")
        lines.append("名称：\(asset.displayName)")
        lines.append("团队 / 颁发者：\(asset.teamName)")
        lines.append("App ID：\(asset.applicationIdentifier)")
        lines.append("到期：\(asset.expiryText)")
        lines.append("平台：\(asset.platforms.joined(separator: ", "))")
        lines.append("设备数：\(asset.deviceCount) · 全设备：\(asset.provisionsAllDevices ? "是" : "否")")
        if let cert = asset.primaryCertificate {
            lines.append("证书：\(cert.subject) · 颁发者 \(cert.issuer) · 到期 \(Humanize.date(cert.notAfter ?? Date()))")
        }
        lines.append("问题：" + SigningCenter.warnings(for: asset).joined(separator: "；"))
        return lines.joined(separator: "\n")
    }

    static func debPrompt(_ result: DebScanResult) -> String {
        var lines: [String] = []
        lines.append("请用简体中文分析这个越狱插件 .deb 的安装脚本与行为风险，指出最值得人工复核的 3 条。")
        lines.append("")
        lines.append("包名：\(result.control.package) \(result.control.version)")
        lines.append("架构：\(result.architecture.family)（\(result.architecture.raw)）")
        lines.append("评级：\(result.rating.title) · \(result.summary)")
        for script in result.scripts {
            lines.append("")
            lines.append("脚本 \(script.name)：")
            for line in script.lines.prefix(60) {
                lines.append("\(line.number): \(line.text)")
            }
        }
        return lines.joined(separator: "\n")
    }

    static let sampleCodePrompt = "请用 Swift 5 写一个最小的示例，说明如何在 iOS 上安全地读取文件大小并计算 SHA-256，不要引入第三方库。"
}
