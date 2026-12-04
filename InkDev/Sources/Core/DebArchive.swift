import Foundation
import Compression

// MARK: - 压缩格式

enum DebCompression: String {
    case none = "不压缩（tar）"
    case gzip = "gzip"
    case xz = "xz"
    case lzma = "lzma（旧式）"
    case bzip2 = "bzip2"
    case zstd = "zstd"
    case unknown = "未知"

    var shortName: String {
        switch self {
        case .none: return "tar"
        case .gzip: return "gz"
        case .xz: return "xz"
        case .lzma: return "lzma"
        case .bzip2: return "bz2"
        case .zstd: return "zst"
        case .unknown: return "?"
        }
    }
}

// MARK: - tar 条目

struct DebTarEntry: Identifiable {
    let id = UUID()
    let path: String
    let size: Int
    let mode: UInt16
    let typeFlag: String
    let linkTarget: String?
    let modified: Date?
    let data: Data?

    var isDirectory: Bool { typeFlag == "5" }
    var isSymlink: Bool { typeFlag == "2" }
    var isRegular: Bool { typeFlag == "0" || typeFlag == "" || typeFlag == "7" }

    var permissionText: String {
        let perm = mode & 0o7777
        var chars = ""
        let bits: [(UInt16, String)] = [(0o400, "r"), (0o200, "w"), (0o100, "x"),
                                        (0o040, "r"), (0o020, "w"), (0o010, "x"),
                                        (0o004, "r"), (0o002, "w"), (0o001, "x")]
        for (bit, symbol) in bits {
            chars += (perm & bit) != 0 ? symbol : "-"
        }
        return String(format: "%04o", perm) + " (" + chars + ")"
    }

    var kindTitle: String {
        if isDirectory { return "目录" }
        if isSymlink { return "软链接" }
        switch typeFlag {
        case "1": return "硬链接"
        case "2": return "软链接"
        case "5": return "目录"
        default: return "文件"
        }
    }
}

// MARK: - tar 解析（POSIX ustar + GNU 长名 + PAX）

enum TarParser {

    static func parse(_ data: Data, maxEntries: Int = 30000) -> [DebTarEntry] {
        let bytes = [UInt8](data)
        var entries: [DebTarEntry] = []
        var offset = 0
        var pendingLongName: String?
        var pendingPAXPath: String?

        while offset + 512 <= bytes.count {
            let header = Array(bytes[offset..<(offset + 512)])
            if header.allSatisfy({ $0 == 0 }) { break }
            // 校验和：有些打包器算的是有符号版本，两种都接受
            let storedChecksum = octal(header, 148, 8)
            guard storedChecksum != nil || header[257] != 0 else { break }

            var name = cString(header, 0, 100)
            let mode = UInt16(octal(header, 100, 8) ?? 0)
            let size = Int(octal(header, 124, 12) ?? 0)
            let mtime = octal(header, 136, 12)
            let typeFlag = String(UnicodeScalar(header[156]))
            let linkName = cString(header, 157, 100)
            let magic = cString(header, 257, 6)
            let prefix = cString(header, 345, 155)

            if magic.hasPrefix("ustar") && !prefix.isEmpty {
                name = prefix + "/" + name
            }

            let dataStart = offset + 512
            let available = max(0, min(size, bytes.count - dataStart))
            let paddedSize = (size + 511) / 512 * 512
            var body: Data? = nil
            if available > 0 {
                body = Data(bytes[dataStart..<(dataStart + available)])
            }

            if typeFlag == "L" {
                // GNU 长文件名：内容就是下一条的名字
                if let body = body, let text = String(data: body, encoding: .utf8) {
                    pendingLongName = text.trimmingCharacters(in: CharacterSet(charactersIn: "\0"))
                }
            } else if typeFlag == "x" || typeFlag == "X" {
                if let body = body, let text = String(data: body, encoding: .utf8) {
                    for line in text.components(separatedBy: "\n") {
                        if line.hasPrefix("path=") {
                            pendingPAXPath = String(line.dropFirst(5))
                        }
                    }
                }
            } else if typeFlag == "g" {
                // 全局 PAX 头，忽略内容
            } else {
                var finalName = name
                if let pax = pendingPAXPath { finalName = pax; pendingPAXPath = nil }
                if let long = pendingLongName { finalName = long; pendingLongName = nil }
                finalName = normalizePath(finalName)
                if !finalName.isEmpty && finalName != "." && finalName != "./" {
                    let date = mtime.map { Date(timeIntervalSince1970: TimeInterval($0)) }
                    entries.append(DebTarEntry(path: finalName,
                                               size: size,
                                               mode: mode,
                                               typeFlag: typeFlag,
                                               linkTarget: linkName.isEmpty ? nil : linkName,
                                               modified: date,
                                               data: typeFlag == "5" ? nil : body))
                }
                if entries.count >= maxEntries { break }
            }

            offset = dataStart + paddedSize
            if paddedSize == 0 && size > 0 { break }
        }
        return entries
    }

    private static func normalizePath(_ raw: String) -> String {
        var path = raw.replacingOccurrences(of: "\0", with: "")
        while path.hasPrefix("./") { path.removeFirst(2) }
        if path.hasPrefix("/") { return path }
        return "/" + path
    }

    private static func cString(_ bytes: [UInt8], _ start: Int, _ length: Int) -> String {
        guard start >= 0, start < bytes.count else { return "" }
        let end = min(bytes.count, start + length)
        var slice = Array(bytes[start..<end])
        while let last = slice.last, last == 0 { slice.removeLast() }
        return String(bytes: slice, encoding: .utf8) ?? ""
    }

    private static func octal(_ bytes: [UInt8], _ start: Int, _ length: Int) -> Int? {
        guard start >= 0, start + length <= bytes.count else { return nil }
        var value = 0
        var sawDigit = false
        for index in start..<(start + length) {
            let byte = bytes[index]
            if byte == 0 || byte == 0x20 {
                if sawDigit { break }
                continue
            }
            guard byte >= 0x30 && byte <= 0x37 else { return sawDigit ? value : nil }
            value = value * 8 + Int(byte - 0x30)
            sawDigit = true
        }
        return sawDigit ? value : nil
    }
}

// MARK: - ar 归档（.deb 外壳）

struct ArMember {
    let name: String
    let data: Data
}

enum ArArchiveReader {

    static func members(in data: Data) -> [ArMember]? {
        let bytes = [UInt8](data)
        guard bytes.count >= 8 else { return nil }
        guard Array(bytes[0..<8]) == Array("!<arch>\n".utf8) else { return nil }

        var members: [ArMember] = []
        var offset = 8
        while offset + 60 <= bytes.count {
            let header = Array(bytes[offset..<(offset + 60)])
            guard header[58] == 0x60, header[59] == 0x0A else { break }

            var name = String(bytes: header[0..<16], encoding: .isoLatin1) ?? ""
            name = name.trimmingCharacters(in: CharacterSet(charactersIn: " \u{0}"))
            if name.hasSuffix("/") { name.removeLast() }

            let sizeText = (String(bytes: header[48..<58], encoding: .isoLatin1) ?? "")
                .trimmingCharacters(in: .whitespaces)
            guard let size = Int(sizeText), size >= 0 else { break }

            let bodyStart = offset + 60
            guard bodyStart <= bytes.count else { break }

            if name.hasPrefix("#1/"), let nameLength = Int(name.dropFirst(3)),
               nameLength >= 0, bodyStart + nameLength <= bytes.count {
                let realName = String(bytes: bytes[bodyStart..<(bodyStart + nameLength)], encoding: .utf8) ?? ""
                let contentStart = bodyStart + nameLength
                let contentSize = max(0, size - nameLength)
                let contentEnd = min(bytes.count, contentStart + contentSize)
                members.append(ArMember(name: realName.trimmingCharacters(in: CharacterSet(charactersIn: "\u{0}")),
                                        data: Data(bytes[contentStart..<contentEnd])))
                offset = contentStart + contentSize
            } else {
                let contentEnd = min(bytes.count, bodyStart + size)
                members.append(ArMember(name: name, data: Data(bytes[bodyStart..<contentEnd])))
                offset = bodyStart + size
            }
            if offset % 2 == 1 { offset += 1 }
        }
        return members.isEmpty ? nil : members
    }
}

// MARK: - 解压

enum DebDecompressor {

    static func kind(forName name: String) -> DebCompression {
        let lower = name.lowercased()
        if lower.hasSuffix(".tar.gz") || lower.hasSuffix(".tgz") || lower.hasSuffix(".gz") { return .gzip }
        if lower.hasSuffix(".tar.xz") || lower.hasSuffix(".xz") { return .xz }
        if lower.hasSuffix(".tar.lzma") || lower.hasSuffix(".lzma") { return .lzma }
        if lower.hasSuffix(".tar.bz2") || lower.hasSuffix(".bz2") { return .bzip2 }
        if lower.hasSuffix(".tar.zst") || lower.hasSuffix(".zst") { return .zstd }
        if lower.hasSuffix(".tar") { return .none }
        return .unknown
    }

    static func kindByMagic(_ data: Data) -> DebCompression? {
        let bytes = [UInt8](data.prefix(8))
        guard bytes.count >= 3 else { return nil }
        if bytes[0] == 0x1F && bytes[1] == 0x8B { return .gzip }
        if bytes.count >= 6 && Array(bytes[0..<6]) == [0xFD, 0x37, 0x7A, 0x58, 0x5A, 0x00] { return .xz }
        if bytes[0] == 0xB5 || bytes[0] == 0x5D { return .lzma }
        if bytes[0] == 0x42 && bytes[1] == 0x5A && bytes[2] == 0x68 { return .bzip2 }
        if bytes.count >= 4 && Array(bytes[0..<4]) == [0x28, 0xB5, 0x2F, 0xFD] { return .zstd }
        return nil
    }

    /// 返回解压后的数据、提醒（可空）、错误说明（可空）
    static func decompress(name: String, data: Data) -> (data: Data?, note: String?, error: String?) {
        var kind = self.kind(forName: name)
        if kind == .unknown || kind == .none {
            if let sniffed = kindByMagic(data) {
                kind = sniffed
            } else if kind == .unknown {
                // 裸 tar 常常直接以文件名开头
                if TarParser.parse(data, maxEntries: 2).isEmpty == false { kind = .none }
            }
        }

        switch kind {
        case .none:
            return (data, nil, nil)
        case .gzip:
            return GzipDecoder.decode(data)
        case .xz:
            return XZDecoder.decode(data)
        case .lzma:
            let result = LZMADecoder.decode(data)
            if result.data == nil {
                return (nil, nil, result.error ?? "旧式 .lzma 解压失败。")
            }
            return (result.data, nil, nil)
        case .bzip2:
            return (nil, nil, "这个包用 bzip2 压缩（.bz2）。iOS 系统框架没有 bzip2 解码器，本工具暂时打不开它，可以请作者改发 .gz 或 .xz 版本。")
        case .zstd:
            return (nil, nil, "这个包用 zstd 压缩（.zst）。iOS 系统没有内置 zstd 解码器，本工具暂时打不开它，可以请作者改发 .gz 或 .xz 版本。")
        case .unknown:
            return (nil, nil, "认不出这个压缩格式（文件名：\(name)），本工具只支持 tar / gz / xz / lzma。")
        }
    }
}

// MARK: - gzip（复用纯 Swift DEFLATE 解码器）

enum GzipDecoder {

    static func decode(_ data: Data) -> (data: Data?, note: String?, error: String?) {
        let bytes = [UInt8](data)
        guard bytes.count >= 18 else {
            return (nil, nil, "gzip 数据太短，文件可能被截断。")
        }
        guard bytes[0] == 0x1F, bytes[1] == 0x8B else {
            return (nil, nil, "不是 gzip 数据（开头不对）。")
        }
        guard bytes[2] == 8 else {
            return (nil, nil, "用了不常见的 gzip 压缩方法（\(bytes[2])），只支持 deflate。")
        }
        let flags = bytes[3]
        var offset = 10

        if flags & 0x04 != 0 { // FEXTRA
            guard offset + 2 <= bytes.count else { return (nil, nil, "gzip 头损坏（FEXTRA）。") }
            let extraLength = Int(bytes[offset]) | (Int(bytes[offset + 1]) << 8)
            offset += 2 + extraLength
        }
        if flags & 0x08 != 0 { // FNAME
            while offset < bytes.count, bytes[offset] != 0 { offset += 1 }
            offset += 1
        }
        if flags & 0x10 != 0 { // FCOMMENT
            while offset < bytes.count, bytes[offset] != 0 { offset += 1 }
            offset += 1
        }
        if flags & 0x02 != 0 { // FHCRC
            offset += 2
        }
        guard offset < bytes.count - 8 else {
            return (nil, nil, "gzip 头之后没有数据。")
        }

        let payload = Data(bytes[offset..<(bytes.count - 8)])
        guard let inflated = DeflateDecoder.decode(payload) else {
            return (nil, nil, "gzip 里的 deflate 数据解不开，文件可能损坏或用了本工具不支持的变体。")
        }

        var note: String? = nil
        let trailerStart = bytes.count - 8
        var storedCRC: UInt32 = 0
        var storedSize: UInt32 = 0
        for index in 0..<4 {
            storedCRC |= UInt32(bytes[trailerStart + index]) << (8 * UInt32(index))
            storedSize |= UInt32(bytes[trailerStart + 4 + index]) << (8 * UInt32(index))
        }
        if CRC32.checksum(inflated) != storedCRC {
            note = "gzip 校验和（CRC32）对不上，文件可能被改过或没下载完整。"
        } else if UInt32(truncatingIfNeeded: inflated.count) != storedSize {
            note = "gzip 记录的解压长度和实际长度不一致，文件可能被截断。"
        }
        return (inflated, note, nil)
    }
}

// MARK: - xz（系统 Compression 框架，LZMA2 in XZ container）

enum XZDecoder {

    static func decode(_ data: Data) -> (data: Data?, note: String?, error: String?) {
        let bytes = [UInt8](data.prefix(6))
        guard bytes.count >= 6, Array(bytes[0..<6]) == [0xFD, 0x37, 0x7A, 0x58, 0x5A, 0x00] else {
            return (nil, nil, "不是标准的 xz 数据（缺少 xz 魔数）。")
        }

        let bufferSize = 64 * 1024
        let destination = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        defer { destination.deallocate() }
        let placeholder = UnsafeMutablePointer<UInt8>.allocate(capacity: 1)
        defer { placeholder.deallocate() }

        var stream = compression_stream(dst_ptr: placeholder,
                                        dst_size: 0,
                                        src_ptr: UnsafePointer(placeholder),
                                        src_size: 0,
                                        state: nil)
        let initStatus = compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_LZMA)
        guard initStatus != COMPRESSION_STATUS_ERROR else {
            return (nil, nil, "系统 LZMA 解码器初始化失败，这个 xz 包暂时打不开。")
        }
        defer { compression_stream_destroy(&stream) }

        var output = Data()
        var failed = false
        var finished = false
        let maxSize = 256 * 1024 * 1024

        data.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.bindMemory(to: UInt8.self).baseAddress else { return }
            stream.src_ptr = base
            stream.src_size = data.count
            var status = COMPRESSION_STATUS_OK
            var guardCount = 0
            repeat {
                stream.dst_ptr = destination
                stream.dst_size = bufferSize
                status = compression_stream_process(&stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                let produced = bufferSize - stream.dst_size
                if produced > 0 {
                    output.append(destination, count: produced)
                }
                if status == COMPRESSION_STATUS_END {
                    finished = true
                    break
                }
                if status == COMPRESSION_STATUS_ERROR {
                    failed = true
                    break
                }
                if output.count > maxSize {
                    failed = true
                    break
                }
                guardCount += 1
                if guardCount > 500000 { break }
            } while status == COMPRESSION_STATUS_OK
        }

        if failed {
            return (nil, nil, "xz 解压失败：数据可能损坏，或用了 LZMA 之外的多重过滤（如 BCJ）。")
        }
        if output.isEmpty {
            return (nil, nil, "xz 解压没有产出数据，文件可能不完整。")
        }
        return (output, finished ? nil : "xz 数据没有正常结束标记，包可能被截断。", nil)
    }
}

// MARK: - 旧式 .lzma（LZMA-Alone，纯 Swift 解码）

/// LZMA1 单文件格式（.lzma）：13 字节头 + range 编码数据。
/// iOS 的 Compression 框架只认 XZ 容器，所以这里手写一个解码器，保证老插件也能拆。
enum LZMADecoder {

    static func decode(_ data: Data, maxSize: Int = 256 * 1024 * 1024) -> (data: Data?, error: String?) {
        let bytes = [UInt8](data)
        guard bytes.count >= 18 else { return (nil, "lzma 数据太短。") }
        let props = bytes[0]
        guard props < 9 * 5 * 5 else { return (nil, "lzma 属性字节无效（\(props)）。") }
        let lc = Int(props % 9)
        let rest = Int(props / 9)
        let lp = rest % 5
        let pb = rest / 5
        guard lc + lp <= 4 else { return (nil, "lzma 的 lc + lp 超出规范（\(lc) + \(lp)）。") }

        var declaredSize: UInt64 = 0
        for index in 5..<13 {
            declaredSize |= UInt64(bytes[index]) << (8 * UInt64(index - 5))
        }

        let decoder = Decoder(bytes: bytes, offset: 13, lc: lc, lp: lp, pb: pb, maxSize: maxSize)
        return decoder.run(declaredSize: declaredSize)
    }

    // MARK: 解码器

    final class Decoder {
        let bytes: [UInt8]
        let lc: Int
        let lp: Int
        let pb: Int
        let maxSize: Int

        var range: UInt32 = 0xFFFFFFFF
        var code: UInt32 = 0
        var position: Int
        var started = false
        var isValid = true

        // 概率模型
        var isMatch = [UInt16](repeating: 1024, count: 12 << 4)
        var isRep = [UInt16](repeating: 1024, count: 12)
        var isRepG0 = [UInt16](repeating: 1024, count: 12)
        var isRepG1 = [UInt16](repeating: 1024, count: 12)
        var isRepG2 = [UInt16](repeating: 1024, count: 12)
        var isRep0Long = [UInt16](repeating: 1024, count: 12 << 4)
        var posSlot = [UInt16](repeating: 1024, count: 4 << 6)
        var specPos = [UInt16](repeating: 1024, count: 114)
        var align = [UInt16](repeating: 1024, count: 16)
        var literal: [UInt16]
        var lenChoice: UInt16 = 1024
        var lenChoice2: UInt16 = 1024
        var lenLow = [UInt16](repeating: 1024, count: 16 * 8)
        var lenMid = [UInt16](repeating: 1024, count: 16 * 8)
        var lenHigh = [UInt16](repeating: 1024, count: 256)
        var repLenChoice: UInt16 = 1024
        var repLenChoice2: UInt16 = 1024
        var repLenLow = [UInt16](repeating: 1024, count: 16 * 8)
        var repLenMid = [UInt16](repeating: 1024, count: 16 * 8)
        var repLenHigh = [UInt16](repeating: 1024, count: 256)

        init(bytes: [UInt8], offset: Int, lc: Int, lp: Int, pb: Int, maxSize: Int) {
            self.bytes = bytes
            self.position = offset
            self.lc = lc
            self.lp = lp
            self.pb = pb
            self.maxSize = maxSize
            self.literal = [UInt16](repeating: 1024, count: 0x300 << (lc + lp))
        }

        // MARK: range 解码基础

        func initRange() -> Bool {
            guard position + 5 <= bytes.count else { return false }
            guard bytes[position] == 0 else { return false }
            position += 1
            code = 0
            for _ in 0..<4 {
                code = (code << 8) | UInt32(bytes[position])
                position += 1
            }
            range = 0xFFFFFFFF
            started = true
            return true
        }

        func normalize() {
            if range < (1 << 24) {
                range <<= 8
                let byte: UInt32 = position < bytes.count ? UInt32(bytes[position]) : 0
                position += 1
                code = (code << 8) | byte
            }
        }

        func decodeBit(_ probs: inout [UInt16], _ index: Int) -> UInt32 {
            let prob = UInt32(probs[index])
            let bound = (range >> 11) &* prob
            let bit: UInt32
            if code < bound {
                range = bound
                probs[index] = UInt16(prob + ((2048 - prob) >> 5))
                bit = 0
            } else {
                range = range &- bound
                code = code &- bound
                probs[index] = UInt16(prob - (prob >> 5))
                bit = 1
            }
            normalize()
            return bit
        }

        func decodeBit(_ prob: inout UInt16) -> UInt32 {
            let value = UInt32(prob)
            let bound = (range >> 11) &* value
            let bit: UInt32
            if code < bound {
                range = bound
                prob = UInt16(value + ((2048 - value) >> 5))
                bit = 0
            } else {
                range = range &- bound
                code = code &- bound
                prob = UInt16(value - (value >> 5))
                bit = 1
            }
            normalize()
            return bit
        }

        func decodeTree(_ probs: inout [UInt16], offset: Int, bits: Int) -> Int {
            var symbol = 1
            for _ in 0..<bits {
                symbol = (symbol << 1) | Int(decodeBit(&probs, offset + symbol))
            }
            return symbol - (1 << bits)
        }

        func decodeReverseTree(_ probs: inout [UInt16], offset: Int, bits: Int) -> Int {
            var symbol = 1
            var value = 0
            for index in 0..<bits {
                let bit = Int(decodeBit(&probs, offset + symbol))
                symbol = (symbol << 1) | bit
                value |= bit << index
            }
            return value
        }

        func decodeDirectBits(_ count: Int) -> UInt32 {
            var result: UInt32 = 0
            for _ in 0..<count {
                range >>= 1
                var bit: UInt32 = 0
                if code >= range {
                    code = code &- range
                    bit = 1
                }
                normalize()
                result = (result << 1) | bit
            }
            return result
        }

        func decodeLength(choice: inout UInt16,
                                   choice2: inout UInt16,
                                   low: inout [UInt16],
                                   mid: inout [UInt16],
                                   high: inout [UInt16],
                                   posState: Int) -> Int {
            if decodeBit(&choice) == 0 {
                return decodeTree(&low, offset: posState << 3, bits: 3)
            }
            if decodeBit(&choice2) == 0 {
                return 8 + decodeTree(&mid, offset: posState << 3, bits: 3)
            }
            return 16 + decodeTree(&high, offset: 0, bits: 8)
        }

        // MARK: 主循环

        func run(declaredSize: UInt64) -> (data: Data?, error: String?) {
            guard initRange() else { return (nil, "lzma 数据头无效。") }
            var output: [UInt8] = []
            let knownSize = declaredSize != UInt64.max
            if knownSize && declaredSize <= UInt64(maxSize) {
                output.reserveCapacity(Int(declaredSize))
            }
            var state = 0
            var rep0 = 0, rep1 = 0, rep2 = 0, rep3 = 0
            let pbMask = (1 << pb) - 1
            let lpMask = (1 << lp) - 1
            var pos = 0
            var steps = 0

            while true {
                if knownSize && pos >= Int(declaredSize) { break }
                if output.count > maxSize { return (nil, "lzma 解压后体积过大，已停止。") }
                steps += 1
                if steps > 20_000_000 { return (nil, "lzma 解码步数异常，文件可能损坏。") }

                let posState = pos & pbMask
                if decodeBit(&isMatch, (state << 4) + posState) == 0 {
                    // 字面量
                    let prevByte = pos > 0 ? Int(output[pos - 1]) : 0
                    let litState = ((pos & lpMask) << lc) + (prevByte >> (8 - lc))
                    let base = 0x300 * litState
                    var symbol = 1

                    if state >= 7 {
                        guard rep0 < pos else { return (nil, "lzma 解码越界（距离超出已解数据）。") }
                        var matchByte = Int(output[pos - rep0 - 1])
                        while symbol < 0x100 {
                            let matchBit = (matchByte >> 7) & 1
                            matchByte <<= 1
                            let bit = Int(decodeBit(&literal, base + 0x100 + (matchBit << 8) + symbol))
                            symbol = (symbol << 1) | bit
                            if matchBit != bit {
                                while symbol < 0x100 {
                                    symbol = (symbol << 1) | Int(decodeBit(&literal, base + symbol))
                                }
                                break
                            }
                        }
                    } else {
                        while symbol < 0x100 {
                            symbol = (symbol << 1) | Int(decodeBit(&literal, base + symbol))
                        }
                    }
                    output.append(UInt8(symbol & 0xFF))
                    pos += 1
                    state = state < 4 ? 0 : (state < 10 ? state - 3 : state - 6)
                    continue
                }

                var length: Int
                if decodeBit(&isRep, state) == 0 {
                    // 新的匹配：距离要重新解码
                    rep3 = rep2
                    rep2 = rep1
                    rep1 = rep0
                    length = decodeLength(choice: &lenChoice,
                                          choice2: &lenChoice2,
                                          low: &lenLow,
                                          mid: &lenMid,
                                          high: &lenHigh,
                                          posState: posState) + 2
                    state = state < 7 ? 7 : 10

                    let lenToPosState = length < 6 ? length - 2 : 3
                    let slot = decodeTree(&posSlot, offset: lenToPosState << 6, bits: 6)
                    if slot < 4 {
                        rep0 = slot
                    } else {
                        let directCount = (slot >> 1) - 1
                        var distance = 2 + (slot & 1)
                        if slot < 14 {
                            distance <<= directCount
                            // 参考实现允许 offset = -1：树从 probs[1] 开始读，正好落在 0
                            let offset = distance - slot - 1
                            guard offset >= -1, offset + (1 << directCount) <= specPos.count else {
                                return (nil, "lzma 距离模型越界。")
                            }
                            distance += decodeReverseTree(&specPos, offset: offset, bits: directCount)
                        } else {
                            distance <<= directCount
                            if directCount > 4 {
                                distance += Int(decodeDirectBits(directCount - 4)) << 4
                            }
                            distance += decodeReverseTree(&align, offset: 0, bits: 4)
                        }
                        rep0 = distance
                        if rep0 == Int(UInt32.max) {
                            // 结束标记
                            break
                        }
                    }
                } else {
                    // 重复匹配：从最近用过的距离里选
                    if decodeBit(&isRepG0, state) == 0 {
                        if decodeBit(&isRep0Long, (state << 4) + posState) == 0 {
                            // 只重复一个字节
                            state = state < 7 ? 9 : 11
                            guard rep0 < pos else { return (nil, "lzma 解码越界（重复距离超出已解数据）。") }
                            output.append(output[pos - rep0 - 1])
                            pos += 1
                            continue
                        }
                    } else {
                        let distance: Int
                        if decodeBit(&isRepG1, state) == 0 {
                            distance = rep1
                        } else {
                            if decodeBit(&isRepG2, state) == 0 {
                                distance = rep2
                            } else {
                                distance = rep3
                                rep3 = rep2
                            }
                            rep2 = rep1
                        }
                        rep1 = rep0
                        rep0 = distance
                    }
                    length = decodeLength(choice: &repLenChoice,
                                          choice2: &repLenChoice2,
                                          low: &repLenLow,
                                          mid: &repLenMid,
                                          high: &repLenHigh,
                                          posState: posState) + 2
                    state = state < 7 ? 8 : 11
                }

                guard rep0 < pos else { return (nil, "lzma 解码越界（匹配距离超出已解数据）。") }
                if pos + length > maxSize { return (nil, "lzma 解压后体积过大，已停止。") }
                for _ in 0..<length {
                    output.append(output[pos - rep0 - 1])
                    pos += 1
                }
            }

            if output.isEmpty { return (nil, "lzma 解压没有产出数据。") }
            return (Data(output), nil)
        }
    }
}

// MARK: - .deb 归档

struct DebMemberInfo: Identifiable {
    let id = UUID()
    let name: String
    let role: String
    let compression: DebCompression
    let compressedSize: Int
    let uncompressedSize: Int
}

struct DebArchive {
    let formatVersion: String
    let members: [DebMemberInfo]
    let controlEntries: [DebTarEntry]
    let dataEntries: [DebTarEntry]
    let warnings: [String]

    var sizeText: String {
        Humanize.byteString(UInt64(members.reduce(0) { $0 + $1.uncompressedSize }))
    }

    static func parse(data: Data) -> (archive: DebArchive?, error: String?) {
        guard data.count > 32 else {
            return (nil, "文件太小，不像一个 .deb 安装包。")
        }
        guard let members = ArArchiveReader.members(in: data) else {
            return (nil, "这不是 .deb：文件开头不是 ar 归档标记（!<arch>）。确认你选的是插件的 .deb，而不是 .ipa 或 .zip。")
        }

        var warnings: [String] = []
        var formatVersion = "?"
        var controlEntries: [DebTarEntry] = []
        var dataEntries: [DebTarEntry] = []
        var infos: [DebMemberInfo] = []
        var foundControl = false
        var foundData = false
        var sawControlMember = false
        var sawDataMember = false

        for member in members {
            let lower = member.name.lowercased()
            if lower == "debian-binary" || lower.hasPrefix("debian-binary") {
                let text = String(data: member.data, encoding: .utf8) ?? ""
                formatVersion = text.trimmingCharacters(in: .whitespacesAndNewlines)
                infos.append(DebMemberInfo(name: member.name,
                                           role: "格式声明",
                                           compression: .none,
                                           compressedSize: member.data.count,
                                           uncompressedSize: member.data.count))
                continue
            }

            let isControl = lower.hasPrefix("control.tar")
            let isData = lower.hasPrefix("data.tar")
            if isControl { sawControlMember = true }
            if isData { sawDataMember = true }
            guard isControl || isData else {
                infos.append(DebMemberInfo(name: member.name,
                                           role: "其他",
                                           compression: DebDecompressor.kind(forName: member.name),
                                           compressedSize: member.data.count,
                                           uncompressedSize: 0))
                continue
            }

            let kind = DebDecompressor.kind(forName: member.name)
            let result = DebDecompressor.decompress(name: member.name, data: member.data)
            if let note = result.note {
                warnings.append("\(member.name)：\(note)")
            }
            guard let tarData = result.data else {
                let message = result.error ?? "解压失败。"
                if isControl {
                    warnings.append("control 归档打不开：\(message)")
                } else {
                    warnings.append("data 归档打不开：\(message)")
                }
                infos.append(DebMemberInfo(name: member.name,
                                           role: isControl ? "control（脚本与元数据）" : "data（实际文件）",
                                           compression: kind,
                                           compressedSize: member.data.count,
                                           uncompressedSize: 0))
                continue
            }

            let entries = TarParser.parse(tarData)
            if isControl {
                foundControl = true
                controlEntries = entries
                if !entries.contains(where: { $0.path.hasSuffix("/control") || $0.path == "/control" }) {
                    warnings.append("control 归档里没有 control 文件，元数据不完整。")
                }
            } else {
                foundData = true
                dataEntries = entries
            }
            infos.append(DebMemberInfo(name: member.name,
                                       role: isControl ? "control（脚本与元数据）" : "data（实际文件）",
                                       compression: kind,
                                       compressedSize: member.data.count,
                                       uncompressedSize: tarData.count))
        }

        if !sawControlMember && !sawDataMember {
            return (nil, "这个包既没有 control.tar 也没有 data.tar，不是完整的 Debian 安装包。")
        }
        if !foundControl {
            warnings.append(sawControlMember
                ? "control 归档没能解开：包名、版本和安装脚本都读不到，只能看文件列表。"
                : "缺少 control.tar：读不到包名、版本和安装脚本，只能看文件列表。")
        }
        if !foundData {
            warnings.append(sawDataMember
                ? "data 归档没能解开：看不到实际安装的文件。"
                : "缺少 data.tar：这个包没有要安装的文件（可能是元包或只跑脚本）。")
        }
        if formatVersion != "2.0" {
            warnings.append("debian-binary 版本是「\(formatVersion)」，不是常见的 2.0，可能不是给 iOS 用的包。")
        }

        let archive = DebArchive(formatVersion: formatVersion,
                                 members: infos,
                                 controlEntries: controlEntries,
                                 dataEntries: dataEntries,
                                 warnings: warnings)
        return (archive, nil)
    }
}
