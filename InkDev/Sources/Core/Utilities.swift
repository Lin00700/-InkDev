import Foundation
import CryptoKit

// MARK: - 文件存放

enum FileStore {
    static var importsDirectory: URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("InkDevImports", isDirectory: true)
        if !FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
        return url
    }

    static var exportsDirectory: URL {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("墨匠导出", isDirectory: true)
        if !FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
        return url
    }

    struct StageFailure: Error {
        let message: String
    }

    /// 把用户选中的文件复制到临时目录，得到稳定可反复读取的副本。
    ///
    /// `asCopy: true` 的选择器一般给的就是沙盒里的副本；但经 iCloud、第三方文件
    /// 提供者或其他 App 容器进来时，仍可能碰上安全作用域与协调读的限制，所以依次尝试：
    /// 直拷 → 安全作用域（调用前已开启）→ NSFileCoordinator → 整读整写。
    static func stageFile(at url: URL) -> Result<URL, StageFailure> {
        let fm = FileManager.default
        let name = url.lastPathComponent.isEmpty ? "import.dat" : url.lastPathComponent
        let stamp = String(Int(Date().timeIntervalSince1970 * 1000) % 100000)
        let dest = importsDirectory.appendingPathComponent(stamp + "-" + name)

        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        if fm.fileExists(atPath: dest.path) { try? fm.removeItem(at: dest) }

        // 1. 直拷
        do {
            try fm.copyItem(at: url, to: dest)
            return .success(dest)
        } catch {
            // 2. 文件协调器：iCloud / 其他 App 容器里的文件要先协调读取
            var coordinatedURL: URL?
            var coordinationError: NSError?
            NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { readURL in
                if fm.fileExists(atPath: dest.path) { try? fm.removeItem(at: dest) }
                do {
                    try fm.copyItem(at: readURL, to: dest)
                    coordinatedURL = dest
                } catch {
                    if let data = try? Data(contentsOf: readURL, options: [.mappedIfSafe]) {
                        do {
                            try data.write(to: dest, options: [.atomic])
                            coordinatedURL = dest
                        } catch {
                            coordinatedURL = nil
                        }
                    }
                }
            }
            if let coordinatedURL = coordinatedURL {
                return .success(coordinatedURL)
            }

            // 3. 整读整写兜底
            if let data = try? Data(contentsOf: url, options: [.mappedIfSafe]) {
                do {
                    try data.write(to: dest, options: [.atomic])
                    return .success(dest)
                } catch {
                    // 落到下面的报错
                }
            }

            let reason: String
            if let coordinationError = coordinationError {
                reason = coordinationError.localizedDescription
            } else {
                reason = (error as NSError).localizedDescription
            }
            return .failure(StageFailure(message: "没能把「\(name)」复制进墨匠的临时目录：\(reason)。如果是 iCloud 里的文件，先在「文件」App 里下载到本机再导入。"))
        }
    }

    /// 旧调用方式，失败时返回 nil
    static func stage(_ url: URL) -> URL? {
        return try? stageFile(at: url).get()
    }

    static func data(_ url: URL) -> Data? {
        try? Data(contentsOf: url, options: [.mappedIfSafe])
    }

    static func text(_ url: URL) -> String? {
        guard let data = data(url) else { return nil }
        if let s = String(data: data, encoding: .utf8) { return s }
        if let s = String(data: data, encoding: .utf16) { return s }
        return String(data: data, encoding: .isoLatin1)
    }

    @discardableResult
    static func writeExport(name: String, data: Data) -> URL? {
        let url = exportsDirectory.appendingPathComponent(name)
        do {
            try data.write(to: url, options: [.atomic])
            return url
        } catch {
            return nil
        }
    }

    @discardableResult
    static func writeExport(name: String, text: String) -> URL? {
        return writeExport(name: name, data: Data(text.utf8))
    }
}

// MARK: - 字节读取

struct ByteReader {
    let bytes: [UInt8]
    var offset: Int = 0

    init(_ data: Data) {
        self.bytes = [UInt8](data)
    }

    init(_ bytes: [UInt8]) {
        self.bytes = bytes
    }

    var count: Int { bytes.count }
    var remaining: Int { max(0, bytes.count - offset) }

    func canRead(_ n: Int) -> Bool {
        return offset + n <= bytes.count && n >= 0
    }

    mutating func skip(_ n: Int) {
        offset = min(bytes.count, max(0, offset + n))
    }

    mutating func seek(_ n: Int) {
        offset = min(bytes.count, max(0, n))
    }

    mutating func u8() -> UInt8? {
        guard canRead(1) else { return nil }
        let v = bytes[offset]
        offset += 1
        return v
    }

    mutating func u16le() -> UInt16? {
        guard canRead(2) else { return nil }
        let v = UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
        offset += 2
        return v
    }

    mutating func u32le() -> UInt32? {
        guard canRead(4) else { return nil }
        var v: UInt32 = 0
        for i in 0..<4 { v |= UInt32(bytes[offset + i]) << (8 * UInt32(i)) }
        offset += 4
        return v
    }

    mutating func u64le() -> UInt64? {
        guard canRead(8) else { return nil }
        var v: UInt64 = 0
        for i in 0..<8 { v |= UInt64(bytes[offset + i]) << (8 * UInt64(i)) }
        offset += 8
        return v
    }

    mutating func u32be() -> UInt32? {
        guard canRead(4) else { return nil }
        var v: UInt32 = 0
        for i in 0..<4 { v = (v << 8) | UInt32(bytes[offset + i]) }
        offset += 4
        return v
    }

    mutating func u64be() -> UInt64? {
        guard canRead(8) else { return nil }
        var v: UInt64 = 0
        for i in 0..<8 { v = (v << 8) | UInt64(bytes[offset + i]) }
        offset += 8
        return v
    }

    mutating func fixedString(_ n: Int) -> String? {
        guard canRead(n) else { return nil }
        var slice = Array(bytes[offset..<(offset + n)])
        offset += n
        while let last = slice.last, last == 0 { slice.removeLast() }
        return String(bytes: slice, encoding: .utf8)
    }

    func data(in range: Range<Int>) -> Data? {
        guard range.lowerBound >= 0, range.upperBound <= bytes.count, range.lowerBound <= range.upperBound else {
            return nil
        }
        return Data(bytes[range])
    }

    func peekU32le(at index: Int) -> UInt32? {
        guard index >= 0, index + 4 <= bytes.count else { return nil }
        var v: UInt32 = 0
        for i in 0..<4 { v |= UInt32(bytes[index + i]) << (8 * UInt32(i)) }
        return v
    }

    func peekU64le(at index: Int) -> UInt64? {
        guard index >= 0, index + 8 <= bytes.count else { return nil }
        var v: UInt64 = 0
        for i in 0..<8 { v |= UInt64(bytes[index + i]) << (8 * UInt64(i)) }
        return v
    }
}

// MARK: - 数据工具

extension Data {
    var hexPreview: String {
        let prefix = self.prefix(24)
        return prefix.map { String(format: "%02X", $0) }.joined(separator: " ")
    }

    func sha256Hex() -> String {
        SHA256.hash(data: self).map { String(format: "%02x", $0) }.joined()
    }

    func sha1Hex() -> String {
        Insecure.SHA1.hash(data: self).map { String(format: "%02x", $0) }.joined()
    }

    /// 在字节流里找一段 ASCII 文本
    func rangeOfASCII(_ needle: String) -> Range<Data.Index>? {
        guard let needleData = needle.data(using: .utf8), !needleData.isEmpty else { return nil }
        return range(of: needleData)
    }

    /// 找 "<?xml" 到 "</plist>" 之间的内容（用于描述文件、签名里的 entitlements）
    func extractPlistXML() -> String? {
        guard let startRange = rangeOfASCII("<?xml") else { return nil }
        guard let endRange = range(of: Data("</plist>".utf8),
                                   in: startRange.lowerBound..<endIndex) else { return nil }
        let slice = self[startRange.lowerBound..<endRange.upperBound]
        return String(data: slice, encoding: .utf8)
    }

    var looksLikeZip: Bool {
        count >= 4 && self[startIndex] == 0x50 && self[startIndex + 1] == 0x4B
    }

    var looksLikeMachO: Bool {
        guard count >= 4 else { return false }
        let magic = [UInt8](prefix(4))
        let candidates: [[UInt8]] = [
            [0xCF, 0xFA, 0xED, 0xFE],  // 64 位小端
            [0xCE, 0xFA, 0xED, 0xFE],  // 32 位小端
            [0xFE, 0xED, 0xFA, 0xCF],  // 64 位大端
            [0xCA, 0xFE, 0xBA, 0xBE],  // FAT 大端
            [0xBE, 0xBA, 0xFE, 0xCA],  // FAT 小端
            [0xCA, 0xFE, 0xBA, 0xBF]   // FAT64
        ]
        return candidates.contains(magic)
    }
}

enum Humanize {
    static func bytes(_ value: Int64) -> String {
        return byteString(UInt64(max(0, value)))
    }

    static func byteString(_ value: UInt64) -> String {
        let units = ["B", "KB", "MB", "GB", "TB"]
        var v = Double(value)
        var index = 0
        while v >= 1024 && index < units.count - 1 {
            v /= 1024
            index += 1
        }
        if index == 0 {
            return "\(Int(v)) B"
        }
        return String(format: "%.2f %@", v, units[index])
    }

    static func hex(_ value: UInt64) -> String {
        return String(format: "0x%llX", value)
    }

    static func hex32(_ value: UInt32) -> String {
        return String(format: "0x%08X", value)
    }

    static func date(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月d日 HH:mm"
        return formatter.string(from: date)
    }

    static func shortDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: date)
    }

    static func days(from now: Date = Date(), to date: Date) -> Int {
        let seconds = date.timeIntervalSince(now)
        return Int(floor(seconds / 86400.0))
    }

    static func duration(_ seconds: Double) -> String {
        if seconds < 60 { return String(format: "%.0f 秒", seconds) }
        let minutes = Int(seconds) / 60
        let hours = minutes / 60
        let days = hours / 24
        if days > 0 { return "\(days) 天 \(hours % 24) 小时" }
        if hours > 0 { return "\(hours) 小时 \(minutes % 60) 分" }
        return "\(minutes) 分钟"
    }
}

enum UUIDTools {
    static func newUUID() -> String {
        UUID().uuidString
    }

    /// 把 Mach-O 里的 16 字节 UUID 转成标准写法
    static func format(_ bytes: [UInt8]) -> String {
        guard bytes.count >= 16 else { return "" }
        let hex = bytes.prefix(16).map { String(format: "%02X", $0) }.joined()
        let parts = [hex.prefix(8),
                     hex.dropFirst(8).prefix(4),
                     hex.dropFirst(12).prefix(4),
                     hex.dropFirst(16).prefix(4),
                     hex.dropFirst(20).prefix(12)]
        return parts.map { String($0) }.joined(separator: "-")
    }
}
