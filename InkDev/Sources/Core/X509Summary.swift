import Foundation

// MARK: - 极简 DER 解析（只为读证书摘要）

struct DERChild {
    let tag: UInt8
    let contentStart: Int
    let contentLength: Int

    var end: Int { contentStart + contentLength }
}

enum DER {
    /// 读取一个 TLV 头，返回标签、内容起点、内容长度
    static func header(_ bytes: [UInt8], at offset: Int) -> (tag: UInt8, contentStart: Int, contentLength: Int)? {
        guard offset >= 0, offset + 2 <= bytes.count else { return nil }
        let tag = bytes[offset]
        var index = offset + 1
        var firstLength = Int(bytes[index])
        index += 1
        var length = 0
        if firstLength & 0x80 == 0 {
            length = firstLength
        } else {
            let count = firstLength & 0x7F
            guard count > 0, count <= 4, index + count <= bytes.count else { return nil }
            for _ in 0..<count {
                length = (length << 8) | Int(bytes[index])
                index += 1
            }
        }
        guard length >= 0, index + length <= bytes.count else { return nil }
        return (tag, index, length)
    }

    static func children(_ bytes: [UInt8], contentStart: Int, contentLength: Int) -> [DERChild] {
        var result: [DERChild] = []
        var cursor = contentStart
        let end = contentStart + contentLength
        while cursor < end, result.count < 64 {
            guard let head = header(bytes, at: cursor) else { break }
            result.append(DERChild(tag: head.tag, contentStart: head.contentStart, contentLength: head.contentLength))
            cursor = head.contentStart + head.contentLength
            if head.contentLength == 0 && head.contentStart == cursor { break }
        }
        return result
    }

    static func string(_ bytes: [UInt8], child: DERChild) -> String {
        let slice = Array(bytes[child.contentStart..<child.end])
        switch child.tag {
        case 0x0C, 0x13, 0x16, 0x1A: // UTF8String / PrintableString / IA5String / VisibleString
            return String(bytes: slice, encoding: .utf8) ?? ""
        case 0x1E: // BMPString
            return String(bytes: slice, encoding: .utf16BigEndian) ?? ""
        case 0x14: // TeletexString
            return String(bytes: slice, encoding: .isoLatin1) ?? ""
        default:
            return String(bytes: slice, encoding: .utf8) ?? ""
        }
    }
}

// MARK: - 证书摘要

struct X509Summary: Identifiable {
    let id = UUID()
    let der: Data
    let sha1: String
    let sha256: String
    let subject: String
    let issuer: String
    let notBefore: Date?
    let notAfter: Date?
    let serial: String

    var isExpired: Bool {
        guard let notAfter = notAfter else { return false }
        return notAfter < Date()
    }

    var daysLeft: Int? {
        guard let notAfter = notAfter else { return nil }
        return Int(floor(notAfter.timeIntervalSinceNow / 86400.0))
    }

    var shortName: String {
        let components = subject.components(separatedBy: ",")
        for part in components {
            let trimmed = part.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("CN=") {
                return String(trimmed.dropFirst(3))
            }
        }
        return subject.isEmpty ? "未知证书" : subject
    }
}

enum X509Parser {
    /// 从 DER 证书里读出主题、签发者、有效期与指纹
    static func summary(der: Data) -> X509Summary {
        let bytes = [UInt8](der)
        var subject = ""
        var issuer = ""
        var notBefore: Date? = nil
        var notAfter: Date? = nil
        var serial = ""

        if let root = DER.header(bytes, at: 0), root.tag == 0x30 {
            let rootChildren = DER.children(bytes, contentStart: root.contentStart, contentLength: root.contentLength)
            if let tbs = rootChildren.first(where: { $0.tag == 0x30 }) {
                var fields = DER.children(bytes, contentStart: tbs.contentStart, contentLength: tbs.contentLength)
                if let first = fields.first, first.tag == 0xA0 {
                    fields.removeFirst()
                }
                if fields.count >= 5 {
                    if fields[0].tag == 0x02 {
                        serial = hexString(bytes, start: fields[0].contentStart, length: fields[0].contentLength)
                    }
                    issuer = nameString(bytes, child: fields[2])
                    let validity = fields[3]
                    let times = DER.children(bytes, contentStart: validity.contentStart, contentLength: validity.contentLength)
                    if times.count >= 2 {
                        notBefore = timeValue(bytes, child: times[0])
                        notAfter = timeValue(bytes, child: times[1])
                    }
                    subject = nameString(bytes, child: fields[4])
                }
            }
        }

        return X509Summary(der: der,
                           sha1: formattedFingerprint(der.sha1Hex()),
                           sha256: formattedFingerprint(der.sha256Hex()),
                           subject: subject,
                           issuer: issuer,
                           notBefore: notBefore,
                           notAfter: notAfter,
                           serial: serial)
    }

    private static func nameString(_ bytes: [UInt8], child: DERChild) -> String {
        var parts: [String] = []
        for rdn in DER.children(bytes, contentStart: child.contentStart, contentLength: child.contentLength) {
            for attribute in DER.children(bytes, contentStart: rdn.contentStart, contentLength: rdn.contentLength) {
                let pair = DER.children(bytes, contentStart: attribute.contentStart, contentLength: attribute.contentLength)
                guard pair.count >= 2, pair[0].tag == 0x06 else { continue }
                let oid = hexString(bytes, start: pair[0].contentStart, length: pair[0].contentLength)
                let value = DER.string(bytes, child: pair[1])
                switch oid {
                case "550403": parts.append("CN=" + value)
                case "550406": parts.append("C=" + value)
                case "550407": parts.append("L=" + value)
                case "550408": parts.append("ST=" + value)
                case "55040A": parts.append("O=" + value)
                case "55040B": parts.append("OU=" + value)
                default: break
                }
            }
        }
        return parts.joined(separator: ", ")
    }

    private static func timeValue(_ bytes: [UInt8], child: DERChild) -> Date? {
        let text = String(bytes: bytes[child.contentStart..<child.end], encoding: .utf8) ?? ""
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        if child.tag == 0x17 { // UTCTime
            formatter.dateFormat = "yyMMddHHmmss'Z'"
            if let date = formatter.date(from: text) { return date }
            formatter.dateFormat = "yyMMddHHmm'Z'"
            return formatter.date(from: text)
        } else if child.tag == 0x18 { // GeneralizedTime
            formatter.dateFormat = "yyyyMMddHHmmss'Z'"
            if let date = formatter.date(from: text) { return date }
            formatter.dateFormat = "yyyyMMddHHmm'Z'"
            return formatter.date(from: text)
        }
        return nil
    }

    private static func hexString(_ bytes: [UInt8], start: Int, length: Int) -> String {
        guard start >= 0, length >= 0, start + length <= bytes.count else { return "" }
        return bytes[start..<(start + length)].map { String(format: "%02X", $0) }.joined()
    }

    /// 把 64 位十六进制指纹变成 AA:BB:CC 形式，便于比对
    static func formattedFingerprint(_ hex: String) -> String {
        var pairs: [String] = []
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2, limitedBy: hex.endIndex) ?? hex.endIndex
            pairs.append(hex[index..<next].uppercased())
            index = next
        }
        return pairs.joined(separator: ":")
    }
}
