import Foundation

// MARK: - 数据模型

struct DylibDependency: Identifiable, Hashable {
    let id = UUID()
    let path: String
    let kind: String          // 加载 / 弱加载 / 重导出 / 自身 ID
    let currentVersion: String
    let compatibilityVersion: String
}

struct MachSectionSummary: Identifiable, Hashable {
    let id = UUID()
    let name: String
    let segment: String
    let size: UInt64
    let offset: UInt64
}

struct MachOSlice {
    let archName: String
    let cpuType: Int32
    let cpuSubtype: Int32
    let fileType: String
    let fileTypeRaw: UInt32
    let is64Bit: Bool
    let loadCommandCount: Int
    let loadCommandBytes: Int
    let flags: UInt32
    let uuid: String
    let minimumOS: String?
    let sdkVersion: String?
    let platform: String?
    let cryptid: UInt32?
    let cryptOffset: UInt32?
    let cryptSize: UInt32?
    let codeSignatureOffset: UInt32?
    let codeSignatureSize: UInt32?
    let entryOffset: UInt64?
    let dylibs: [DylibDependency]
    let rpaths: [String]
    let segments: [MachSectionSummary]
    let entitlementsXML: String?
    let rawSize: Int
}

struct MachOInfo {
    let fileName: String
    let isFat: Bool
    let slices: [MachOSlice]
    let fileSize: Int

    var primary: MachOSlice? {
        // 优先 arm64 真机切片
        if let arm = slices.first(where: { $0.archName.contains("arm64") && !$0.archName.contains("simulator") }) {
            return arm
        }
        return slices.first
    }

    var allDylibs: [DylibDependency] {
        var seen = Set<String>()
        var result: [DylibDependency] = []
        for slice in slices {
            for dylib in slice.dylibs where !seen.contains(dylib.path) {
                seen.insert(dylib.path)
                result.append(dylib)
            }
        }
        return result
    }

    var entitlements: [String: Any]? {
        if let xml = primary?.entitlementsXML, let data = xml.data(using: .utf8) {
            return (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any]
        }
        return nil
    }
}

// MARK: - 解析器

enum MachOParser {

    static func parse(data: Data, fileName: String) -> MachOInfo? {
        let bytes = [UInt8](data)
        guard bytes.count >= 28 else { return nil }
        var reader = ByteReader(bytes)
        guard let magicLE = reader.u32le() else { return nil }
        reader.seek(0)

        // FAT（胖二进制）
        if magicLE == 0xBEBAFECA || magicLE == 0xBFBAFECA {
            return parseFat(bytes: bytes, fileName: fileName, is64: magicLE == 0xBFBAFECA)
        }
        if let slice = parseSlice(bytes: bytes, offset: 0, length: bytes.count) {
            return MachOInfo(fileName: fileName, isFat: false, slices: [slice], fileSize: bytes.count)
        }
        return nil
    }

    private static func parseFat(bytes: [UInt8], fileName: String, is64: Bool) -> MachOInfo? {
        var reader = ByteReader(bytes)
        reader.seek(4)
        guard let count = reader.u32be(), count > 0, count < 32 else { return nil }
        var slices: [MachOSlice] = []
        for _ in 0..<Int(count) {
            if is64 {
                guard let _ = reader.u32be(),  // cputype
                      let _ = reader.u32be(),  // cpusubtype
                      let offset = reader.u64be(),
                      let size = reader.u64be(),
                      let _ = reader.u32be(),  // align
                      let _ = reader.u32be() else { break }  // reserved
                let start = Int(offset)
                let length = Int(size)
                guard start >= 0, length > 0, start + length <= bytes.count else { continue }
                let sliceBytes = Array(bytes[start..<(start + length)])
                if let slice = parseSlice(bytes: sliceBytes, offset: 0, length: sliceBytes.count) {
                    slices.append(slice)
                }
            } else {
                guard let _ = reader.u32be(),
                      let _ = reader.u32be(),
                      let offset = reader.u32be(),
                      let size = reader.u32be(),
                      let _ = reader.u32be() else { break }
                reader.skip(0)
                let start = Int(offset)
                let length = Int(size)
                guard start >= 0, length > 0, start + length <= bytes.count else { continue }
                let sliceBytes = Array(bytes[start..<(start + length)])
                if let slice = parseSlice(bytes: sliceBytes, offset: 0, length: sliceBytes.count) {
                    slices.append(slice)
                }
            }
        }
        guard !slices.isEmpty else { return nil }
        return MachOInfo(fileName: fileName, isFat: true, slices: slices, fileSize: bytes.count)
    }

    private static func parseSlice(bytes: [UInt8], offset: Int, length: Int) -> MachOSlice? {
        guard bytes.count >= 28 else { return nil }
        var reader = ByteReader(bytes)
        guard let magic = reader.u32le() else { return nil }
        let is64: Bool
        let littleEndian: Bool
        switch magic {
        case 0xFEEDFACF:
            is64 = true; littleEndian = true
        case 0xFEEDFACE:
            is64 = false; littleEndian = true
        case 0xCFFAEDFE:
            is64 = true; littleEndian = false
        case 0xCEFAEDFE:
            is64 = false; littleEndian = false
        default:
            return nil
        }

        reader.seek(4)
        let cpuType = littleEndian ? Int32(bitPattern: reader.u32le() ?? 0) : Int32(bitPattern: reader.u32be() ?? 0)
        let cpuSubtype = littleEndian ? Int32(bitPattern: reader.u32le() ?? 0) : Int32(bitPattern: reader.u32be() ?? 0)
        let fileType = littleEndian ? (reader.u32le() ?? 0) : (reader.u32be() ?? 0)
        let ncmds = littleEndian ? (reader.u32le() ?? 0) : (reader.u32be() ?? 0)
        let sizeofcmds = littleEndian ? (reader.u32le() ?? 0) : (reader.u32be() ?? 0)
        let flags = littleEndian ? (reader.u32le() ?? 0) : (reader.u32be() ?? 0)
        if is64 { reader.skip(4) }

        let headerSize = is64 ? 32 : 28
        var cursor = headerSize
        var uuid = ""
        var minimumOS: String? = nil
        var sdkVersion: String? = nil
        var platform: String? = nil
        var cryptid: UInt32? = nil
        var cryptOffset: UInt32? = nil
        var cryptSize: UInt32? = nil
        var codeSigOffset: UInt32? = nil
        var codeSigSize: UInt32? = nil
        var entryOffset: UInt64? = nil
        var dylibs: [DylibDependency] = []
        var rpaths: [String] = []
        var segments: [MachSectionSummary] = []

        func read(_ r: inout ByteReader) -> UInt32 {
            return littleEndian ? (r.u32le() ?? 0) : (r.u32be() ?? 0)
        }
        func read64(_ r: inout ByteReader) -> UInt64 {
            return littleEndian ? (r.u64le() ?? 0) : (r.u64be() ?? 0)
        }

        for _ in 0..<Int(ncmds) {
            let cmdStart = cursor
            guard cmdStart + 8 <= bytes.count else { break }
            var commandReader = ByteReader(bytes)
            commandReader.seek(cmdStart)
            let cmd = read(&commandReader)
            let cmdSize = read(&commandReader)
            guard cmdSize >= 8, cmdStart + Int(cmdSize) <= bytes.count else { break }

            switch cmd {
            case 0x19: // LC_SEGMENT_64
                if is64, cmdSize >= 72 {
                    let segName = cString(bytes, at: cmdStart + 8, max: 16)
                    var r = ByteReader(bytes)
                    r.seek(cmdStart + 24)
                    let vmaddr = littleEndian ? (r.u64le() ?? 0) : (r.u64be() ?? 0)
                    let vmsize = littleEndian ? (r.u64le() ?? 0) : (r.u64be() ?? 0)
                    let fileoff = littleEndian ? (r.u64le() ?? 0) : (r.u64be() ?? 0)
                    let filesize = littleEndian ? (r.u64le() ?? 0) : (r.u64be() ?? 0)
                    if segName == "__TEXT" {
                        segments.append(MachSectionSummary(name: "__TEXT", segment: segName, size: vmsize, offset: fileoff))
                    }
                    _ = vmaddr
                    if segName == "__LINKEDIT" {
                        segments.append(MachSectionSummary(name: "__LINKEDIT", segment: segName, size: filesize, offset: fileoff))
                    }
                }
            case 0x1B: // LC_UUID
                if cmdSize >= 24 {
                    let start = cmdStart + 8
                    if start + 16 <= bytes.count {
                        uuid = UUIDTools.format(Array(bytes[start..<(start + 16)]))
                    }
                }
            case 0x32: // LC_BUILD_VERSION
                if cmdSize >= 24 {
                    var r = ByteReader(bytes)
                    r.seek(cmdStart + 8)
                    let platformRaw = read(&r)
                    let minos = read(&r)
                    let sdk = read(&r)
                    platform = platformName(platformRaw)
                    minimumOS = versionString(minos)
                    sdkVersion = versionString(sdk)
                }
            case 0x25: // LC_VERSION_MIN_IPHONEOS
                if cmdSize >= 16 {
                    var r = ByteReader(bytes)
                    r.seek(cmdStart + 8)
                    let version = read(&r)
                    let sdk = read(&r)
                    minimumOS = versionString(version)
                    sdkVersion = versionString(sdk)
                    platform = "iOS"
                }
            case 0x2C: // LC_ENCRYPTION_INFO_64
                if cmdSize >= 20 {
                    var r = ByteReader(bytes)
                    r.seek(cmdStart + 8)
                    cryptOffset = read(&r)
                    cryptSize = read(&r)
                    cryptid = read(&r)
                }
            case 0x21: // LC_ENCRYPTION_INFO
                if cmdSize >= 20 {
                    var r = ByteReader(bytes)
                    r.seek(cmdStart + 8)
                    cryptOffset = read(&r)
                    cryptSize = read(&r)
                    cryptid = read(&r)
                }
            case 0x1D: // LC_CODE_SIGNATURE
                if cmdSize >= 16 {
                    var r = ByteReader(bytes)
                    r.seek(cmdStart + 8)
                    codeSigOffset = read(&r)
                    codeSigSize = read(&r)
                }
            case 0x28: // LC_MAIN
                if cmdSize >= 16 {
                    var r = ByteReader(bytes)
                    r.seek(cmdStart + 8)
                    entryOffset = read64(&r)
                }
            case 0xC, 0x80000018, 0x8000001F, 0xD: // dylib 相关
                if cmdSize >= 24 {
                    var r = ByteReader(bytes)
                    r.seek(cmdStart + 8)
                    let nameOffset = read(&r)
                    let timestamp = read(&r)
                    let current = read(&r)
                    let compat = read(&r)
                    _ = timestamp
                    let nameStart = cmdStart + Int(nameOffset)
                    let path = cString(bytes, at: nameStart, max: Int(cmdSize))
                    let kind: String
                    switch cmd {
                    case 0xC: kind = "加载"
                    case 0x80000018: kind = "弱加载"
                    case 0x8000001F: kind = "重导出"
                    default: kind = "自身 ID"
                    }
                    if !path.isEmpty {
                        dylibs.append(DylibDependency(path: path,
                                                      kind: kind,
                                                      currentVersion: versionString(current),
                                                      compatibilityVersion: versionString(compat)))
                    }
                }
            case 0x8000001C: // LC_RPATH
                if cmdSize >= 12 {
                    var r = ByteReader(bytes)
                    r.seek(cmdStart + 8)
                    let pathOffset = read(&r)
                    let path = cString(bytes, at: cmdStart + Int(pathOffset), max: Int(cmdSize))
                    if !path.isEmpty { rpaths.append(path) }
                }
            default:
                break
            }
            cursor = cmdStart + Int(cmdSize)
        }

        var entitlementsXML: String? = nil
        if let sigOffset = codeSigOffset, let sigSize = codeSigSize, sigSize > 0 {
            let start = Int(sigOffset)
            let end = start + Int(sigSize)
            if start >= 0, end <= bytes.count {
                let signatureData = Data(bytes[start..<end])
                entitlementsXML = CodeSignatureReader.entitlementsXML(from: signatureData)
            }
        }

        return MachOSlice(archName: archName(cpuType: cpuType, cpuSubtype: cpuSubtype),
                          cpuType: cpuType,
                          cpuSubtype: cpuSubtype,
                          fileType: fileTypeName(fileType),
                          fileTypeRaw: fileType,
                          is64Bit: is64,
                          loadCommandCount: Int(ncmds),
                          loadCommandBytes: Int(sizeofcmds),
                          flags: flags,
                          uuid: uuid,
                          minimumOS: minimumOS,
                          sdkVersion: sdkVersion,
                          platform: platform,
                          cryptid: cryptid,
                          cryptOffset: cryptOffset,
                          cryptSize: cryptSize,
                          codeSignatureOffset: codeSigOffset,
                          codeSignatureSize: codeSigSize,
                          entryOffset: entryOffset,
                          dylibs: dylibs,
                          rpaths: rpaths,
                          segments: segments,
                          entitlementsXML: entitlementsXML,
                          rawSize: length)
    }

    private static func cString(_ bytes: [UInt8], at start: Int, max maxLength: Int) -> String {
        guard start >= 0, start < bytes.count else { return "" }
        var end = start
        let limit = min(bytes.count, start + max(1, maxLength))
        while end < limit, bytes[end] != 0 { end += 1 }
        return String(bytes: bytes[start..<end], encoding: .utf8) ?? ""
    }

    static func versionString(_ value: UInt32) -> String {
        let major = (value >> 16) & 0xFFFF
        let minor = (value >> 8) & 0xFF
        let patch = value & 0xFF
        if patch != 0 { return "\(major).\(minor).\(patch)" }
        return "\(major).\(minor)"
    }

    static func platformName(_ value: UInt32) -> String {
        switch value {
        case 1: return "macOS"
        case 2: return "iOS"
        case 3: return "tvOS"
        case 4: return "watchOS"
        case 6: return "Mac Catalyst"
        case 7: return "iOS 模拟器"
        case 8: return "tvOS 模拟器"
        case 9: return "watchOS 模拟器"
        case 11: return "visionOS"
        default: return "平台 \(value)"
        }
    }

    static func archName(cpuType: Int32, cpuSubtype: Int32) -> String {
        switch cpuType {
        case 0x0100000C:
            if cpuSubtype == 2 { return "arm64e" }
            return "arm64"
        case 12:
            return "armv7"
        case 0x01000007:
            return "x86_64"
        case 7:
            return "i386"
        default:
            return "cpu(\(cpuType))"
        }
    }

    static func fileTypeName(_ value: UInt32) -> String {
        switch value {
        case 1: return "目标文件（OBJECT）"
        case 2: return "可执行文件（EXECUTE）"
        case 3: return "固定地址镜像（FVMLIB）"
        case 4: return "核心转储（CORE）"
        case 5: return "预加载镜像（PRELOAD）"
        case 6: return "动态库（DYLIB）"
        case 7: return "动态链接器（DYLINKER）"
        case 8: return "Bundle 插件（BUNDLE）"
        case 9: return "动态库桩（DYLIB_STUB）"
        case 10: return "调试符号（DSYM）"
        case 11: return "内核扩展（KEXT_BUNDLE）"
        case 12: return "文件集（FILESET）"
        default: return "类型 \(value)"
        }
    }
}

// MARK: - 代码签名里的 Entitlements

enum CodeSignatureReader {
    /// SuperBlob: magic 0xFA DE 0C C0, length, count, [type, offset]...，type 5 是 entitlements
    static func entitlementsXML(from signature: Data) -> String? {
        let bytes = [UInt8](signature)
        guard bytes.count >= 12 else { return nil }
        var reader = ByteReader(bytes)
        guard let magic = reader.u32be(), magic == 0xFADE0CC0 else {
            // 有些包直接就是 entitlements blob
            return directEntitlements(bytes, offset: 0)
        }
        guard let _ = reader.u32be(), let count = reader.u32be(), count < 64 else { return nil }
        for _ in 0..<Int(count) {
            guard let type = reader.u32be(), let offset = reader.u32be() else { break }
            if type == 5 {
                return directEntitlements(bytes, offset: Int(offset))
            }
        }
        return nil
    }

    private static func directEntitlements(_ bytes: [UInt8], offset: Int) -> String? {
        guard offset >= 0, offset + 8 <= bytes.count else { return nil }
        var reader = ByteReader(bytes)
        reader.seek(offset)
        guard let magic = reader.u32be(), magic == 0xFADE7171,
              let length = reader.u32be() else { return nil }
        let payloadStart = offset + 8
        let payloadEnd = min(bytes.count, offset + Int(length))
        guard payloadStart < payloadEnd else { return nil }
        let payload = Data(bytes[payloadStart..<payloadEnd])
        if let xml = payload.extractPlistXML() {
            return xml
        }
        if let string = String(data: payload, encoding: .utf8) {
            return string.trimmingCharacters(in: CharacterSet(charactersIn: "\0"))
        }
        return nil
    }
}
