import Foundation

// MARK: - JWT

struct JWTToken {
    let headerJSON: String
    let payloadJSON: String
    let signatureHex: String
    let algorithm: String
    let type: String
    let issuedAt: Date?
    let expiresAt: Date?
    let notBefore: Date?
    let notes: [String]
    let segments: Int

    var isExpired: Bool {
        guard let expiresAt = expiresAt else { return false }
        return expiresAt < Date()
    }
}

enum JWTParser {
    static func parse(_ text: String) -> JWTToken? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\n", with: "")
        let parts = trimmed.components(separatedBy: ".")
        guard parts.count >= 2 else { return nil }
        guard let headerData = Base64Tool.decode(parts[0]),
              let payloadData = Base64Tool.decode(parts[1]) else { return nil }
        let headerObject = (try? JSONSerialization.jsonObject(with: headerData)) as? [String: Any] ?? [:]
        let payloadObject = (try? JSONSerialization.jsonObject(with: payloadData)) as? [String: Any] ?? [:]

        let headerPretty = FormatTool.prettyJSON(headerData) ?? (String(data: headerData, encoding: .utf8) ?? "")
        let payloadPretty = FormatTool.prettyJSON(payloadData) ?? (String(data: payloadData, encoding: .utf8) ?? "")

        let algorithm = (headerObject["alg"] as? String) ?? "—"
        let type = (headerObject["typ"] as? String) ?? "—"

        var signatureHex = "（无签名段）"
        var notes: [String] = []
        if parts.count >= 3, let signature = Base64Tool.decode(parts[2]) {
            signatureHex = signature.map { String(format: "%02x", $0) }.joined()
        }
        if parts.count == 2 {
            notes.append("这个 JWT 只有两段，签名段为空（alg 可能是 none）。仅适合演示，不能用于真实鉴权。")
        }
        if algorithm.uppercased() == "NONE" {
            notes.append("alg = none 表示不签名，任何服务端接受它都是严重漏洞。")
        }
        if algorithm.uppercased().hasPrefix("HS") {
            notes.append("HS 系列用共享密钥做 HMAC，离线只能拆内容，验证签名需要密钥。")
        }
        if algorithm.uppercased().hasPrefix("RS") || algorithm.uppercased().hasPrefix("ES") {
            notes.append("RS/ES 系列用公钥验签；拿到服务端公钥才能在离线环境验证。")
        }
        notes.append("载荷只是 Base64URL 编码，不是加密：任何人都能读出里面的字段，别放密码等敏感信息。")

        let issued = (payloadObject["iat"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
        let expires = (payloadObject["exp"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
        let notBefore = (payloadObject["nbf"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }

        return JWTToken(headerJSON: headerPretty,
                        payloadJSON: payloadPretty,
                        signatureHex: signatureHex,
                        algorithm: algorithm,
                        type: type,
                        issuedAt: issued,
                        expiresAt: expires,
                        notBefore: notBefore,
                        notes: notes,
                        segments: parts.count)
    }

    static var sample: String {
        let header = "{\"alg\":\"HS256\",\"typ\":\"JWT\",\"kid\":\"inkdev-demo\"}"
        let payload = "{\"sub\":\"1234567890\",\"name\":\"林\",\"role\":\"developer\",\"iat\":1700000000,\"exp\":1900000000}"
        let headerPart = Base64Tool.encode(Data(header.utf8))
        let payloadPart = Base64Tool.encode(Data(payload.utf8))
        let signature = Data(repeating: 0x5A, count: 32)
        return headerPart + "." + payloadPart + "." + Base64Tool.encode(signature)
    }
}

// MARK: - Base64 / Hex

enum Base64Tool {
    static func normalize(_ text: String) -> String {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        s = s.replacingOccurrences(of: "-", with: "+")
        s = s.replacingOccurrences(of: "_", with: "/")
        s = s.replacingOccurrences(of: " ", with: "")
        s = s.replacingOccurrences(of: "\n", with: "")
        let remainder = s.count % 4
        if remainder != 0 {
            s += String(repeating: "=", count: 4 - remainder)
        }
        return s
    }

    static func decode(_ text: String) -> Data? {
        let normalized = normalize(text)
        guard !normalized.isEmpty else { return nil }
        return Data(base64Encoded: normalized, options: [.ignoreUnknownCharacters])
    }

    static func encode(_ data: Data) -> String {
        return data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

enum HexTool {
    static func decode(_ text: String) -> Data? {
        var cleaned = text.lowercased()
        cleaned = cleaned.replacingOccurrences(of: "0x", with: "")
        cleaned = cleaned.replacingOccurrences(of: " ", with: "")
        cleaned = cleaned.replacingOccurrences(of: "\n", with: "")
        cleaned = cleaned.replacingOccurrences(of: ":", with: "")
        cleaned = cleaned.replacingOccurrences(of: "<", with: "")
        cleaned = cleaned.replacingOccurrences(of: ">", with: "")
        guard cleaned.count % 2 == 0, !cleaned.isEmpty else { return nil }
        var data = Data()
        var index = cleaned.startIndex
        while index < cleaned.endIndex {
            let next = cleaned.index(index, offsetBy: 2)
            let pair = cleaned[index..<next]
            guard let byte = UInt8(pair, radix: 16) else { return nil }
            data.append(byte)
            index = next
        }
        return data
    }

    static func dump(_ data: Data, limit: Int = 2048) -> String {
        let bytes = [UInt8](data.prefix(limit))
        var lines: [String] = []
        var offset = 0
        while offset < bytes.count {
            let end = min(offset + 16, bytes.count)
            let slice = bytes[offset..<end]
            let hex = slice.map { String(format: "%02X", $0) }.joined(separator: " ")
            let ascii = slice.map { byte -> String in
                if byte >= 32 && byte < 127 { return String(UnicodeScalar(byte)) }
                return "."
            }.joined()
            let paddedHex = hex.padding(toLength: 47, withPad: " ", startingAt: 0)
            lines.append(String(format: "%08X  ", offset) + paddedHex + "  " + ascii)
            offset = end
        }
        if data.count > limit {
            lines.append("…（仅显示前 \(limit) 字节，共 \(data.count) 字节）")
        }
        return lines.joined(separator: "\n")
    }
}

// MARK: - 格式转换

enum FormatTool {

    static func prettyJSON(_ data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data) else { return nil }
        guard JSONSerialization.isValidJSONObject(object),
              let pretty = try? JSONSerialization.data(withJSONObject: object,
                                                        options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else {
            return nil
        }
        return String(data: pretty, encoding: .utf8)
    }

    static func prettyJSON(_ object: Any) -> String? {
        guard JSONSerialization.isValidJSONObject(object),
              let pretty = try? JSONSerialization.data(withJSONObject: object,
                                                        options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else {
            return nil
        }
        return String(data: pretty, encoding: .utf8)
    }

    /// 把任意 plist 对象转成可 JSON 序列化的结构
    static func jsonCompatible(_ value: Any) -> Any {
        if let dict = value as? [String: Any] {
            var result: [String: Any] = [:]
            for (key, item) in dict {
                result[key] = jsonCompatible(item)
            }
            return result
        }
        if let array = value as? [Any] {
            return array.map { jsonCompatible($0) }
        }
        if let data = value as? Data {
            return ["__data__": data.base64EncodedString(),
                    "__bytes__": data.count,
                    "__note__": "二进制数据，用 Base64 表示"]
        }
        if let date = value as? Date {
            return ["__date__": ISO8601DateFormatter().string(from: date)]
        }
        if let number = value as? NSNumber {
            return number
        }
        if let string = value as? String {
            return string
        }
        return String(describing: value)
    }

    /// 把 JSON 结构还原成 plist 能接受的对象（识别 __data__ / __date__ 约定）
    static func plistCompatible(_ value: Any) -> Any {
        if let dict = value as? [String: Any] {
            if dict.count >= 1, let base64 = dict["__data__"] as? String,
               let data = Data(base64Encoded: base64) {
                return data
            }
            if dict.count >= 1, let iso = dict["__date__"] as? String {
                let formatter = ISO8601DateFormatter()
                if let date = formatter.date(from: iso) { return date }
            }
            var result: [String: Any] = [:]
            for (key, item) in dict {
                result[key] = plistCompatible(item)
            }
            return result
        }
        if let array = value as? [Any] {
            return array.map { plistCompatible($0) }
        }
        return value
    }

    static func plistSummary(_ data: Data) -> (format: String, object: Any?, error: String?) {
        var format = PropertyListSerialization.PropertyListFormat.xml
        do {
            let object = try PropertyListSerialization.propertyList(from: data, options: [], format: &format)
            let name = format == .binary ? "二进制 plist（bplist）" : "XML plist"
            return (name, object, nil)
        } catch {
            return ("无法识别", nil, "这不是合法的 plist：\(error.localizedDescription)")
        }
    }

    static func jsonFromPlist(_ data: Data) -> (json: String?, format: String, error: String?) {
        let summary = plistSummary(data)
        guard let object = summary.object else {
            return (nil, summary.format, summary.error)
        }
        let compatible = jsonCompatible(object)
        guard JSONSerialization.isValidJSONObject(compatible),
              let json = prettyJSON(compatible) else {
            return (nil, summary.format, "内容里有 JSON 无法表示的类型。")
        }
        return (json, summary.format, nil)
    }

    static func plistDataFromJSON(_ text: String, binary: Bool) -> (data: Data?, error: String?) {
        guard let jsonData = text.data(using: .utf8) else {
            return (nil, "文本编码有误。")
        }
        do {
            let object = try JSONSerialization.jsonObject(with: jsonData, options: [.fragmentsAllowed])
            let converted = plistCompatible(object)
            guard PropertyListSerialization.propertyList(converted, isValidFor: binary ? .binary : .xml) else {
                return (nil, "这段 JSON 无法转换成 plist（顶层必须是字典或数组）。")
            }
            let data = try PropertyListSerialization.data(fromPropertyList: converted,
                                                          format: binary ? .binary : .xml,
                                                          options: 0)
            return (data, nil)
        } catch {
            return (nil, "JSON 解析失败：\(error.localizedDescription)")
        }
    }

    static func detectKind(_ data: Data) -> String {
        if data.looksLikeZip { return "ZIP / IPA 压缩包" }
        if data.looksLikeMachO { return "Mach-O 可执行文件" }
        if data.starts(with: Data("bplist00".utf8)) { return "二进制 plist" }
        if let head = String(data: data.prefix(64), encoding: .utf8), head.contains("<plist") {
            return "XML plist"
        }
        if let head = String(data: data.prefix(16), encoding: .utf8), head.trimmingCharacters(in: .whitespaces).hasPrefix("{") {
            return "JSON 文本"
        }
        if let _ = data.extractPlistXML() { return "CMS 包裹的 plist（描述文件）" }
        if data.count >= 4 {
            let bytes = [UInt8](data.prefix(4))
            if bytes[0] == 0x30 && bytes[1] == 0x82 { return "DER / PKCS#12 二进制" }
        }
        return "未知二进制"
    }

    /// 把描述文件/代码签名里取出的 XML 再转成可读 JSON
    static func jsonFromXMLPlist(_ xml: String) -> String? {
        guard let data = xml.data(using: .utf8) else { return nil }
        let result = jsonFromPlist(data)
        return result.json
    }
}

// MARK: - 内容类型猜测

enum FileKindDetector {
    static func describe(url: URL, data: Data) -> String {
        let ext = url.pathExtension.lowercased()
        switch ext {
        case "ipa": return "iOS 应用包（IPA）"
        case "mobileprovision": return "描述文件（mobileprovision）"
        case "p12", "pfx": return "证书包（PKCS#12）"
        case "ips": return "崩溃报告（ips）"
        case "crash": return "崩溃日志（crash）"
        case "plist": return "属性列表（plist）"
        case "ttf", "otf", "ttc": return "字体文件"
        case "json": return "JSON 文本"
        default: return FormatTool.detectKind(data)
        }
    }
}
