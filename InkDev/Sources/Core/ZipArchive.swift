import Foundation
import Compression

// MARK: - CRC32

enum CRC32 {
    private static let table: [UInt32] = {
        var table = [UInt32](repeating: 0, count: 256)
        for i in 0..<256 {
            var c = UInt32(i)
            for _ in 0..<8 {
                c = (c & 1) == 1 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1)
            }
            table[i] = c
        }
        return table
    }()

    static func checksum(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
        }
        return crc ^ 0xFFFFFFFF
    }
}

// MARK: - Adler-32（补 zlib 校验尾用）

enum Adler32 {
    static func checksum(_ data: Data) -> UInt32 {
        var a: UInt32 = 1
        var b: UInt32 = 0
        for byte in data {
            a = (a &+ UInt32(byte)) % 65521
            b = (b &+ a) % 65521
        }
        return (b << 16) | a
    }
}

// MARK: - 解压（系统 Compression 框架，无第三方库）

enum Inflater {
    /// 解压 ZIP 里的 deflate 数据。
    ///
    /// ZIP 存的是裸 deflate 流（RFC 1951），而 Compression 的 COMPRESSION_ZLIB 期望 zlib 包装（RFC 1950）。
    /// 因此依次尝试：
    /// 1. 原样交给解码器（部分系统的解码器能直接吃裸流）；
    /// 2. 补一个 zlib 头再试；
    /// 3. 用第 2 步的部分输出算出 Adler-32，补上完整校验尾再试一次，拿到完整数据。
    static func inflateRaw(_ input: Data, expectedSize: Int) -> Data? {
        guard !input.isEmpty else { return Data() }

        // 首选自带解码器：不依赖系统对裸 deflate 的容忍度，结果可预测
        if let decoded = DeflateDecoder.decode(input, expectedSize: expectedSize) {
            if expectedSize <= 0 || decoded.count == expectedSize {
                return decoded
            }
            // 长度对不上时继续用系统解码器复核
        }

        let direct = stream(input)
        if direct.complete, !direct.data.isEmpty {
            return direct.data
        }

        var wrapped = Data([0x78, 0x9C])
        wrapped.append(input)
        let zlibAttempt = stream(wrapped)
        if zlibAttempt.complete {
            return zlibAttempt.data
        }
        guard !zlibAttempt.data.isEmpty else {
            return direct.data.isEmpty ? nil : direct.data
        }

        // 补 Adler-32 校验尾，让严格的解码器走到 STREAM_END
        var withChecksum = wrapped
        let adler = Adler32.checksum(zlibAttempt.data)
        withChecksum.append(UInt8((adler >> 24) & 0xFF))
        withChecksum.append(UInt8((adler >> 16) & 0xFF))
        withChecksum.append(UInt8((adler >> 8) & 0xFF))
        withChecksum.append(UInt8(adler & 0xFF))
        let checked = stream(withChecksum)
        if checked.complete, !checked.data.isEmpty {
            return checked.data
        }
        // 至少把已经解出来的部分交回去（Info.plist / 小的 Mach-O 通常一次就出全）
        return zlibAttempt.data
    }

    private static func stream(_ input: Data) -> (data: Data, complete: Bool) {
        var output = Data()
        var complete = false
        let bufferSize = 64 * 1024
        let destination = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        defer { destination.deallocate() }

        // 导入的 C 结构体没有零参数初始化器，指针字段又是非可选的：
        // 先用 1 字节占位指针建结构体，随后立刻换成真正的输入/输出缓冲。
        let placeholder = UnsafeMutablePointer<UInt8>.allocate(capacity: 1)
        defer { placeholder.deallocate() }
        var stream = compression_stream(dst_ptr: placeholder,
                                        dst_size: 0,
                                        src_ptr: UnsafePointer(placeholder),
                                        src_size: 0,
                                        state: nil)
        let initStatus = compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB)
        guard initStatus != COMPRESSION_STATUS_ERROR else { return (Data(), false) }
        defer { compression_stream_destroy(&stream) }

        input.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.bindMemory(to: UInt8.self).baseAddress else { return }
            stream.src_ptr = base
            stream.src_size = input.count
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
                    complete = true
                    break
                }
                if status == COMPRESSION_STATUS_ERROR {
                    break
                }
                guardCount += 1
                if guardCount > 200000 { break }
            } while status == COMPRESSION_STATUS_OK
        }
        return (output, complete)
    }
}

// MARK: - ZIP 中央目录解析

struct ZipEntry: Identifiable {
    let index: Int
    let name: String
    let compressionMethod: UInt16
    let crc32: UInt32
    let compressedSize: UInt32
    let uncompressedSize: UInt32
    let localHeaderOffset: UInt32
    let modifiedDate: Date?
    let isDirectory: Bool

    var id: Int { index }

    var methodName: String {
        switch compressionMethod {
        case 0: return "存储（未压缩）"
        case 8: return "Deflate"
        case 12: return "BZIP2"
        case 14: return "LZMA"
        case 93: return "Zstandard"
        case 99: return "AES 加密"
        default: return "方法 \(compressionMethod)"
        }
    }

    var displaySize: String {
        return Humanize.byteString(UInt64(uncompressedSize))
    }

    /// 估算压缩率
    var compressionRatio: Double {
        guard uncompressedSize > 0 else { return 0 }
        return Double(compressedSize) / Double(uncompressedSize)
    }
}

struct ZipArchive {
    let data: Data
    private let bytes: [UInt8]
    let entries: [ZipEntry]
    let archiveComment: String
    let totalSize: Int
    let centralDirectoryOffset: Int

    init?(data: Data) {
        self.data = data
        let raw = [UInt8](data)
        self.bytes = raw
        self.totalSize = raw.count
        guard raw.count > 22 else { return nil }

        // 1. 从尾部往前找 EOCD（0x06054B50）
        var eocd = -1
        let lowerBound = max(0, raw.count - 22 - 65535)
        var scan = raw.count - 22
        while scan >= lowerBound {
            if raw[scan] == 0x50, raw[scan + 1] == 0x4B, raw[scan + 2] == 0x05, raw[scan + 3] == 0x06 {
                eocd = scan
                break
            }
            scan -= 1
        }
        guard eocd >= 0, eocd + 22 <= raw.count else { return nil }

        var reader = ByteReader(data)
        reader.seek(eocd + 4)
        guard let diskNumber = reader.u16le(),
              let centralDisk = reader.u16le(),
              let entriesOnDisk = reader.u16le(),
              let totalEntries = reader.u16le(),
              let cdSize = reader.u32le(),
              let cdOffset = reader.u32le(),
              let commentLength = reader.u16le() else { return nil }
        _ = diskNumber
        _ = centralDisk
        _ = entriesOnDisk

        var comment = ""
        if commentLength > 0, reader.canRead(Int(commentLength)) {
            let commentBytes = raw[reader.offset..<(reader.offset + Int(commentLength))]
            comment = String(bytes: commentBytes, encoding: .utf8) ?? ""
        }
        self.archiveComment = comment
        self.centralDirectoryOffset = Int(cdOffset)

        // 2. 遍历中央目录
        var list: [ZipEntry] = []
        var cursor = Int(cdOffset)
        var index = 0
        let limit = min(raw.count, Int(cdOffset) + Int(cdSize))
        while cursor + 46 <= limit && index < Int(totalEntries) {
            guard raw[cursor] == 0x50, raw[cursor + 1] == 0x4B,
                  raw[cursor + 2] == 0x01, raw[cursor + 3] == 0x02 else { break }
            var r = ByteReader(data)
            r.seek(cursor + 10)
            guard let method = r.u16le(),
                  let modTime = r.u16le(),
                  let modDate = r.u16le(),
                  let crc = r.u32le(),
                  let compSize = r.u32le(),
                  let uncompSize = r.u32le(),
                  let nameLength = r.u16le(),
                  let extraLength = r.u16le(),
                  let entryCommentLength = r.u16le() else { break }
            r.seek(cursor + 42)
            guard let localOffset = r.u32le() else { break }
            let nameStart = cursor + 46
            guard nameStart + Int(nameLength) <= raw.count else { break }
            let nameBytes = raw[nameStart..<(nameStart + Int(nameLength))]
            let name = String(bytes: nameBytes, encoding: .utf8)
                ?? String(bytes: nameBytes, encoding: .isoLatin1)
                ?? "未命名条目"
            let entry = ZipEntry(index: index,
                                 name: name,
                                 compressionMethod: method,
                                 crc32: crc,
                                 compressedSize: compSize,
                                 uncompressedSize: uncompSize,
                                 localHeaderOffset: localOffset,
                                 modifiedDate: Self.dosDate(date: modDate, time: modTime),
                                 isDirectory: name.hasSuffix("/"))
            list.append(entry)
            index += 1
            cursor = nameStart + Int(nameLength) + Int(extraLength) + Int(entryCommentLength)
        }
        guard !list.isEmpty else { return nil }
        self.entries = list
    }

    /// 解出单个条目的原始数据（按需解压，不整包展开）
    func extract(_ entry: ZipEntry) -> Data? {
        let offset = Int(entry.localHeaderOffset)
        guard offset >= 0, offset + 30 <= bytes.count else { return nil }
        guard bytes[offset] == 0x50, bytes[offset + 1] == 0x4B,
              bytes[offset + 2] == 0x03, bytes[offset + 3] == 0x04 else { return nil }
        var reader = ByteReader(data)
        reader.seek(offset + 26)
        guard let nameLength = reader.u16le(), let extraLength = reader.u16le() else { return nil }
        let dataStart = offset + 30 + Int(nameLength) + Int(extraLength)
        let dataEnd = dataStart + Int(entry.compressedSize)
        guard dataStart >= 0, dataEnd <= bytes.count, dataStart <= dataEnd else { return nil }
        let compressed = Data(bytes[dataStart..<dataEnd])

        if entry.isDirectory { return Data() }
        switch entry.compressionMethod {
        case 0:
            return compressed
        case 8:
            return Inflater.inflateRaw(compressed, expectedSize: Int(entry.uncompressedSize))
        default:
            return nil
        }
    }

    /// 解出并校验 CRC
    func extractVerified(_ entry: ZipEntry) -> (data: Data?, crcOK: Bool) {
        guard let data = extract(entry) else { return (nil, false) }
        let crc = CRC32.checksum(data)
        return (data, crc == entry.crc32)
    }

    func entries(inDirectory prefix: String) -> [ZipEntry] {
        return entries.filter { $0.name.hasPrefix(prefix) }
    }

    func entry(named name: String) -> ZipEntry? {
        return entries.first { $0.name == name }
    }

    var largestEntries: [ZipEntry] {
        return entries
            .filter { !$0.isDirectory }
            .sorted { $0.uncompressedSize > $1.uncompressedSize }
    }

    private static func dosDate(date: UInt16, time: UInt16) -> Date? {
        let day = Int(date & 0x1F)
        let month = Int((date >> 5) & 0x0F)
        let year = Int((date >> 9) & 0x7F) + 1980
        let second = Int(time & 0x1F) * 2
        let minute = Int((time >> 5) & 0x3F)
        let hour = Int((time >> 11) & 0x1F)
        guard month >= 1, month <= 12, day >= 1, day <= 31 else { return nil }
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        components.second = second
        return Calendar(identifier: .gregorian).date(from: components)
    }
}
