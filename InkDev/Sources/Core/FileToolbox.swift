import Foundation

// MARK: - SHA-256（纯 Swift，避免第三方依赖，也便于在 Linux 上跑测试）

enum SHA256Digest {
    private static let k: [UInt32] = [
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
        0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
        0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
        0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
        0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
        0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
        0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2
    ]

    static func hash(_ data: Data) -> String {
        var h: [UInt32] = [0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
                           0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19]
        var message = [UInt8](data)
        let bitLength = UInt64(message.count) * 8
        message.append(0x80)
        while message.count % 64 != 56 { message.append(0) }
        for shift in stride(from: 56, through: 0, by: -8) {
            message.append(UInt8((bitLength >> UInt64(shift)) & 0xFF))
        }

        var w = [UInt32](repeating: 0, count: 64)
        var chunkStart = 0
        while chunkStart < message.count {
            for i in 0..<16 {
                let base = chunkStart + i * 4
                w[i] = (UInt32(message[base]) << 24)
                    | (UInt32(message[base + 1]) << 16)
                    | (UInt32(message[base + 2]) << 8)
                    | UInt32(message[base + 3])
            }
            for i in 16..<64 {
                let s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >> 3)
                let s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >> 10)
                w[i] = w[i - 16] &+ s0 &+ w[i - 7] &+ s1
            }
            var a = h[0], b = h[1], c = h[2], d = h[3]
            var e = h[4], f = h[5], g = h[6], hh = h[7]
            for i in 0..<64 {
                let s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25)
                let ch = (e & f) ^ ((~e) & g)
                let temp1 = hh &+ s1 &+ ch &+ k[i] &+ w[i]
                let s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22)
                let maj = (a & b) ^ (a & c) ^ (b & c)
                let temp2 = s0 &+ maj
                hh = g; g = f; f = e; e = d &+ temp1
                d = c; c = b; b = a; a = temp1 &+ temp2
            }
            h[0] = h[0] &+ a; h[1] = h[1] &+ b; h[2] = h[2] &+ c; h[3] = h[3] &+ d
            h[4] = h[4] &+ e; h[5] = h[5] &+ f; h[6] = h[6] &+ g; h[7] = h[7] &+ hh
            chunkStart += 64
        }
        return h.map { String(format: "%08x", $0) }.joined()
    }

    private static func rotr(_ value: UInt32, _ amount: UInt32) -> UInt32 {
        return (value >> amount) | (value << (32 - amount))
    }
}

// MARK: - 写一个最简单的 ZIP（仅存储，不压缩）

enum SimpleZipWriter {
    static func archive(entries: [(name: String, data: Data)]) -> Data {
        var output = Data()
        var central = Data()
        let now = Date()
        let (dosTime, dosDate) = dosStamp(now)

        for entry in entries {
            let nameData = Data(entry.name.utf8)
            let crc = CRC32.checksum(entry.data)
            let size = UInt32(truncatingIfNeeded: entry.data.count)
            let offset = UInt32(truncatingIfNeeded: output.count)

            output.append(le32(0x04034B50))
            output.append(le16(20))
            output.append(le16(0x0800))     // UTF-8 文件名
            output.append(le16(0))          // 存储
            output.append(le16(dosTime))
            output.append(le16(dosDate))
            output.append(le32(crc))
            output.append(le32(size))
            output.append(le32(size))
            output.append(le16(UInt16(truncatingIfNeeded: nameData.count)))
            output.append(le16(0))
            output.append(nameData)
            output.append(entry.data)

            central.append(le32(0x02014B50))
            central.append(le16(20))
            central.append(le16(20))
            central.append(le16(0x0800))
            central.append(le16(0))
            central.append(le16(dosTime))
            central.append(le16(dosDate))
            central.append(le32(crc))
            central.append(le32(size))
            central.append(le32(size))
            central.append(le16(UInt16(truncatingIfNeeded: nameData.count)))
            central.append(le16(0))
            central.append(le16(0))
            central.append(le16(0))
            central.append(le16(0))
            central.append(le32(0))
            central.append(le32(offset))
            central.append(nameData)
        }

        let centralOffset = UInt32(truncatingIfNeeded: output.count)
        output.append(central)
        output.append(le32(0x06054B50))
        output.append(le16(0))
        output.append(le16(0))
        output.append(le16(UInt16(truncatingIfNeeded: entries.count)))
        output.append(le16(UInt16(truncatingIfNeeded: entries.count)))
        output.append(le32(UInt32(truncatingIfNeeded: central.count)))
        output.append(le32(centralOffset))
        output.append(le16(0))
        return output
    }

    private static func le16(_ value: UInt16) -> Data {
        return Data([UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF)])
    }

    private static func le32(_ value: UInt32) -> Data {
        return Data([UInt8(value & 0xFF),
                     UInt8((value >> 8) & 0xFF),
                     UInt8((value >> 16) & 0xFF),
                     UInt8((value >> 24) & 0xFF)])
    }

    private static func dosStamp(_ date: Date) -> (UInt16, UInt16) {
        let calendar = Calendar(identifier: .gregorian)
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let year = max(1980, parts.year ?? 2024) - 1980
        let month = parts.month ?? 1
        let day = parts.day ?? 1
        let hour = parts.hour ?? 0
        let minute = parts.minute ?? 0
        let second = (parts.second ?? 0) / 2
        let dosTimeValue = UInt16((hour << 11) | (minute << 5) | second)
        let dosDateValue = UInt16((year << 9) | (month << 5) | day)
        return (dosTimeValue, dosDateValue)
    }
}

// MARK: - 文件树

struct ContainerFileRow: Identifiable {
    let id = UUID()
    let path: String
    let name: String
    let size: Int
    let depth: Int
    let isDirectory: Bool
    let childCount: Int
}

enum ContainerTool {
    /// 从「路径 → 大小」表构建目录树行（缩进展示用）
    static func rows(files: [String: Int], includeDirectories: Bool = true) -> [ContainerFileRow] {
        guard !files.isEmpty else { return [] }
        var directories: Set<String> = []
        if includeDirectories {
            for path in files.keys {
                var parts = path.components(separatedBy: "/")
                if parts.count <= 1 { continue }
                parts.removeLast()
                var current = ""
                for part in parts where !part.isEmpty {
                    current += part + "/"
                    directories.insert(current)
                }
            }
        }
        var all: [(path: String, size: Int, isDirectory: Bool)] = []
        for path in directories {
            all.append((path, 0, true))
        }
        for (path, size) in files {
            all.append((path, size, false))
        }
        all.sort { $0.path < $1.path }
        var result: [ContainerFileRow] = []
        for item in all {
            let trimmed = item.isDirectory ? String(item.path.dropLast()) : item.path
            let depth = max(0, trimmed.components(separatedBy: "/").count - 1)
            let name = trimmed.components(separatedBy: "/").last ?? trimmed
            let children = item.isDirectory
                ? all.filter { $0.isDirectory ? $0.path.hasPrefix(item.path) && $0.path != item.path : $0.path.hasPrefix(item.path) }.count
                : 0
            result.append(ContainerFileRow(path: item.path,
                                           name: name,
                                           size: item.size,
                                           depth: depth,
                                           isDirectory: item.isDirectory,
                                           childCount: children))
        }
        return result
    }

    static func sizeRanking(files: [String: Int], limit: Int = 60) -> [(String, Int)] {
        return files.sorted { $0.value > $1.value }.prefix(limit).map { ($0.key, $0.value) }
    }
}

// MARK: - 哈希 / 重复文件

struct FileHashResult: Identifiable {
    let id = UUID()
    let path: String
    let size: Int
    let sha256: String
}

struct DuplicateGroup: Identifiable {
    let id = UUID()
    let sha256: String
    let files: [FileHashResult]
    let wastedBytes: Int

    var totalBytes: Int { files.reduce(0) { $0 + $1.size } }
}

enum ContainerHashing {
    /// 对容器里的所有非目录文件计算 SHA-256；用大小预筛，避免对全部文件做哈希
    static func hashFiles(data: Data, archive: ZipArchive, limit: Int = 600) -> [FileHashResult] {
        var results: [FileHashResult] = []
        let entries = archive.entries
            .filter { !$0.isDirectory && $0.uncompressedSize > 0 }
            .sorted { $0.uncompressedSize > $1.uncompressedSize }
            .prefix(limit)
        for entry in entries {
            guard let fileData = archive.extract(entry) else { continue }
            results.append(FileHashResult(path: entry.name,
                                          size: Int(entry.uncompressedSize),
                                          sha256: SHA256Digest.hash(fileData)))
        }
        return results
    }

    static func duplicates(in results: [FileHashResult]) -> [DuplicateGroup] {
        var groups: [String: [FileHashResult]] = [:]
        for result in results {
            groups[result.sha256, default: []].append(result)
        }
        var duplicates: [DuplicateGroup] = []
        for (hash, files) in groups where files.count > 1 {
            let sizes = files.map { $0.size }.sorted()
            let wasted = sizes.dropLast().reduce(0, +)
            duplicates.append(DuplicateGroup(sha256: hash, files: files, wastedBytes: wasted))
        }
        return duplicates.sorted { $0.wastedBytes > $1.wastedBytes }
    }
}
