import Foundation

// MARK: - 依赖模型

enum DylibDependencyKind: String {
    case load = "LC_LOAD_DYLIB"
    case weakLoad = "LC_LOAD_WEAK_DYLIB"
    case reexport = "LC_REEXPORT_DYLIB"
    case lazyLoad = "LC_LAZY_LOAD_DYLIB"
    case upward = "LC_LOAD_UPWARD_DYLIB"
    case identity = "LC_ID_DYLIB"

    var title: String {
        switch self {
        case .load: return "加载"
        case .weakLoad: return "弱加载"
        case .reexport: return "重导出"
        case .lazyLoad: return "懒加载"
        case .upward: return "向上加载"
        case .identity: return "自身 ID"
        }
    }
}

enum DylibDependencyCategory: String {
    case identity = "自身标识"
    case system = "系统库"
    case jailbreakFramework = "越狱注入框架"
    case jailbreakPath = "越狱私有路径"
    case privatePath = "可疑私有路径"
    case relative = "包内相对路径"
    case thirdParty = "第三方库"

    var title: String { rawValue }
}

struct DylibDependencyEntry: Identifiable, Hashable {
    let id = UUID()
    let path: String
    let command: String
    let kind: DylibDependencyKind
    let currentVersion: String
    let compatibilityVersion: String
    let category: DylibDependencyCategory
    let level: DebRiskLevel
    let plain: String

    var shortName: String {
        path.components(separatedBy: "/").last ?? path
    }

    var isJailbreak: Bool {
        category == .jailbreakFramework || category == .jailbreakPath
    }

    var isSystem: Bool {
        category == .system
    }
}

// MARK: - Hook 特征

struct DylibHookFinding: Identifiable {
    let id = UUID()
    let name: String
    let family: String
    let level: DebRiskLevel
    let evidence: String
    let plain: String
}

// MARK: - 敏感行为

struct DylibPrivacyFinding: Identifiable {
    let id = UUID()
    let area: String
    let title: String
    let level: DebRiskLevel
    let apis: [String]
    let plain: String
}

// MARK: - 外联线索

enum DylibEndpointKind: String {
    case url = "网址"
    case ip = "IP 地址"
    case domain = "域名"
    case bundleID = "Bundle ID"
}

struct DylibEndpoint: Identifiable {
    let id = UUID()
    let kind: DylibEndpointKind
    let value: String
    let level: DebRiskLevel
    let note: String
}

// MARK: - 区段熵

struct DylibSectionEntropy: Identifiable {
    let id = UUID()
    let segment: String
    let section: String
    let size: UInt64
    let offset: UInt64
    let entropy: Double
    let level: DebRiskLevel
    let note: String

    var title: String {
        section.isEmpty ? segment : section
    }
}

// MARK: - 切片

struct DylibSliceReport: Identifiable {
    let id = UUID()
    let arch: String
    let cpuType: Int32
    let cpuSubtype: Int32
    let fileType: String
    let fileTypeRaw: UInt32
    let is64Bit: Bool
    let platform: String?
    let minimumOS: String?
    let sdkVersion: String?
    let uuid: String
    let installName: String?
    let flags: UInt32
    let cryptid: UInt32
    let hasCodeSignature: Bool
    let rpaths: [String]
    let sections: [DylibSectionEntropy]
    let symbolCount: Int
    let importedCount: Int
    let exportedCount: Int
    let swiftSymbolCount: Int
    let objcClassCount: Int
    let sizeBytes: Int
    let note: String

    var isDylib: Bool { fileTypeRaw == 6 }
    var isBundle: Bool { fileTypeRaw == 8 }

    var highestSectionEntropy: DylibSectionEntropy? {
        sections.max { $0.entropy < $1.entropy }
    }

    var platformLine: String {
        let platformText = platform ?? "平台未声明"
        if let os = minimumOS {
            return platformText + " · 最低系统 " + os
        }
        return platformText + " · 最低系统未声明"
    }

    var symbolLine: String {
        "共 \(symbolCount) 个 · 导入 \(importedCount) · 导出 \(exportedCount)"
    }
}

// MARK: - 风险分项

struct DylibRiskDimension: Identifiable {
    let id = UUID()
    let key: String
    let name: String
    let icon: String
    let level: DebRiskLevel
    let confidence: Int
    let summary: String
    let points: [String]
}

// MARK: - 分析结果

struct DylibAnalysis {
    let fileName: String
    let fileSize: Int
    let sha256: String
    let isFat: Bool
    let slices: [DylibSliceReport]
    let dependencies: [DylibDependencyEntry]
    let hooks: [DylibHookFinding]
    let privacy: [DylibPrivacyFinding]
    let endpoints: [DylibEndpoint]
    let risk: [DylibRiskDimension]
    let overall: DebRiskLevel
    let headline: String
    let verdict: String
    let advice: [String]
    let stringCount: Int
    let isSample: Bool

    var archList: String {
        let names = slices.map { $0.arch }
        return names.isEmpty ? "—" : names.joined(separator: " + ")
    }

    var jailbreakDependencyCount: Int {
        dependencies.filter { $0.isJailbreak }.count
    }

    var systemDependencyCount: Int {
        dependencies.filter { $0.isSystem }.count
    }

    var redCount: Int { risk.filter { $0.level == .red }.count }
    var yellowCount: Int { risk.filter { $0.level == .yellow }.count }

    var riskyThreatCount: Int {
        let hookRisks = hooks.filter { $0.level != .green }.count
        let privacyRisks = privacy.filter { $0.level != .green }.count
        return hookRisks + privacyRisks + endpoints.count
    }

    var primarySlice: DylibSliceReport? {
        if let arm = slices.first(where: { $0.arch == "arm64" || $0.arch == "arm64e" }) {
            return arm
        }
        return slices.first
    }

    /// 摘要一行，给报告中心和提示条用
    var summaryText: String {
        let parts = [
            "\(primarySlice?.fileType ?? "未能识别")",
            archList,
            "依赖 \(dependencies.count) 个（越狱 \(jailbreakDependencyCount)）",
            "Hook 痕迹 \(hooks.count) 处",
            "敏感行为 \(privacy.count) 类",
            "外联字符串 \(endpoints.count) 条"
        ]
        return parts.joined(separator: " · ")
    }

    /// 同时具备「读隐私 + 有外联地址」时，白话提醒一句
    var combinationWarning: String? {
        let hasPrivacy = privacy.contains { $0.level == .yellow || $0.level == .red }
        let hasOutbound = endpoints.contains { $0.level == .yellow || $0.level == .red }
        guard hasPrivacy, hasOutbound else { return nil }
        return "它既能碰到敏感数据（\(privacy.prefix(2).map { $0.area }.joined(separator: "、"))），又带有外联地址。单看每一项都不算恶意——统计 SDK 也这样——但「读 + 传」同时出现时，最值得回头确认一次来源。"
    }

    var markdown: String {
        DylibAnalyzer.markdown(self)
    }
}

// MARK: - 分析器

enum DylibAnalyzer {

    // MARK: 入口

    static func analyze(url: URL) -> (analysis: DylibAnalysis?, error: String?) {
        guard let data = FileStore.data(url) else {
            return (nil, "读不到文件。可能它还在 iCloud 里没下载完，先到「文件」App 里点开一次再导入。")
        }
        return analyze(data: data, fileName: url.lastPathComponent)
    }

    static func analyze(data: Data, fileName: String) -> (analysis: DylibAnalysis?, error: String?) {
        guard data.count >= 32 else {
            return (nil, "这个文件只有 \(data.count) 字节，比任何 Mach-O 头部都小，不像动态库。")
        }
        guard data.looksLikeMachO else {
            let ext = (fileName as NSString).pathExtension.lowercased()
            if ext == "dylib" || ext == "framework" {
                return (nil, "后缀是 .\(ext)，但开头不是 Mach-O 魔数。可能是空壳文件、被截断的下载，或者被人故意改了后缀。")
            }
            return (nil, "这不是 Mach-O 二进制（开头不是 0xFEEDFACF / FAT 魔数）。静态库 .a、源码、脚本都不在检测范围内。")
        }

        let bytes = [UInt8](data)
        let slices = extractSlices(bytes: bytes)
        guard !slices.isEmpty else {
            return (nil, "看起来像 Mach-O，但切片表读不出来（文件可能被截断或头部损坏）。")
        }

        var sliceReports: [DylibSliceReport] = []
        var allDependencies: [DylibDependencyEntry] = []
        var symbolNames: [String] = []

        for slice in slices {
            guard let parsed = parseSlice(bytes: bytes, slice: slice) else { continue }
            sliceReports.append(parsed.report)
            allDependencies.append(contentsOf: parsed.dependencies)
            symbolNames.append(contentsOf: parsed.symbolNames)
        }

        guard !sliceReports.isEmpty else {
            return (nil, "每个切片都没能解析出完整的加载命令，文件可能被裁切过。")
        }

        let strings = printableStrings(bytes, minLength: 5, limit: 32 * 1024 * 1024, maxCount: 120_000)
        let dependencies = dedupeDependencies(allDependencies)
        let hooks = detectHooks(symbolNames: symbolNames, strings: strings)
        let privacy = detectPrivacy(symbolNames: symbolNames, strings: strings)
        let endpoints = detectEndpoints(strings: strings)
        let risk = buildRisk(slices: sliceReports,
                             dependencies: dependencies,
                             hooks: hooks,
                             privacy: privacy,
                             endpoints: endpoints,
                             stringCount: strings.count,
                             fileSize: data.count)
        let overall = DebRiskLevel.worst(risk.map { $0.level })
        let isSample = fileName.lowercased().contains("sample-tweak")

        let analysis = DylibAnalysis(fileName: fileName,
                                     fileSize: data.count,
                                     sha256: data.sha256Hex(),
                                     isFat: slices.count > 1,
                                     slices: sliceReports,
                                     dependencies: dependencies,
                                     hooks: hooks,
                                     privacy: privacy,
                                     endpoints: endpoints,
                                     risk: risk,
                                     overall: overall,
                                     headline: headline(overall: overall, risk: risk),
                                     verdict: verdict(overall: overall,
                                                      risk: risk,
                                                      hooks: hooks,
                                                      privacy: privacy,
                                                      endpoints: endpoints,
                                                      slices: sliceReports,
                                                      isSample: isSample),
                                     advice: advice(overall: overall, endpoints: endpoints, slices: sliceReports),
                                     stringCount: strings.count,
                                     isSample: isSample)
        return (analysis, nil)
    }

    // MARK: 切片表

    private struct RawSlice {
        let arch: String
        let cpuType: Int32
        let cpuSubtype: Int32
        let offset: Int
        let size: Int
    }

    private static func extractSlices(bytes: [UInt8]) -> [RawSlice] {
        guard bytes.count >= 8 else { return [] }
        var reader = ByteReader(bytes)
        guard let magicLE = reader.u32le() else { return [] }

        // FAT / FAT64
        if magicLE == 0xBEBAFECA || magicLE == 0xBFBAFECA {
            let is64 = magicLE == 0xBFBAFECA
            var countReader = ByteReader(bytes)
            countReader.seek(4)
            guard let count = countReader.u32be(), count > 0, count < 64 else { return [] }
            var slices: [RawSlice] = []
            var cursor = 8
            for _ in 0..<Int(count) {
                guard cursor + 20 <= bytes.count else { break }
                var entry = ByteReader(bytes)
                entry.seek(cursor)
                let cpuType = Int32(bitPattern: entry.u32be() ?? 0)
                let cpuSubtype = Int32(bitPattern: entry.u32be() ?? 0)
                var offset = 0
                var size = 0
                if is64 {
                    guard cursor + 32 <= bytes.count else { break }
                    offset = Int(entry.u64be() ?? 0)
                    size = Int(entry.u64be() ?? 0)
                    cursor += 32
                } else {
                    offset = Int(entry.u32be() ?? 0)
                    size = Int(entry.u32be() ?? 0)
                    cursor += 20
                }
                guard offset > 0, size > 0, offset + size <= bytes.count else { continue }
                slices.append(RawSlice(arch: MachOParser.archName(cpuType: cpuType, cpuSubtype: cpuSubtype),
                                       cpuType: cpuType,
                                       cpuSubtype: cpuSubtype,
                                       offset: offset,
                                       size: size))
            }
            return slices
        }

        // 单个 Mach-O（顺带按魔数判断是不是 64 位）
        var single = ByteReader(bytes)
        single.seek(4)
        guard let cpuTypeRaw = single.u32le(), let subtypeRaw = single.u32le() else { return [] }
        return [RawSlice(arch: MachOParser.archName(cpuType: Int32(bitPattern: cpuTypeRaw),
                                                    cpuSubtype: Int32(bitPattern: subtypeRaw)),
                         cpuType: Int32(bitPattern: cpuTypeRaw),
                         cpuSubtype: Int32(bitPattern: subtypeRaw),
                         offset: 0,
                         size: bytes.count)]
    }

    // MARK: 单切片解析

    private struct SliceParse {
        let report: DylibSliceReport
        let dependencies: [DylibDependencyEntry]
        let symbolNames: [String]
    }

    private static func parseSlice(bytes: [UInt8], slice: RawSlice) -> SliceParse? {
        guard slice.offset >= 0, slice.size > 0, slice.offset + slice.size <= bytes.count else { return nil }
        let sliceBytes = Array(bytes[slice.offset..<(slice.offset + slice.size)])
        guard sliceBytes.count >= 28 else { return nil }

        var reader = ByteReader(sliceBytes)
        guard let magic = reader.u32le() else { return nil }
        let is64: Bool
        let littleEndian: Bool
        switch magic {
        case 0xFEEDFACF: is64 = true; littleEndian = true
        case 0xFEEDFACE: is64 = false; littleEndian = true
        case 0xCFFAEDFE: is64 = true; littleEndian = false
        case 0xCEFAEDFE: is64 = false; littleEndian = false
        default: return nil
        }

        func read32(_ r: inout ByteReader) -> UInt32 {
            return littleEndian ? (r.u32le() ?? 0) : (r.u32be() ?? 0)
        }
        func read64(_ r: inout ByteReader) -> UInt64 {
            return littleEndian ? (r.u64le() ?? 0) : (r.u64be() ?? 0)
        }

        reader.seek(4)
        let cpuType = Int32(bitPattern: read32(&reader))
        let cpuSubtype = Int32(bitPattern: read32(&reader))
        let fileType = read32(&reader)
        let ncmds = read32(&reader)
        _ = read32(&reader) // sizeofcmds
        let flags = read32(&reader)

        let headerSize = is64 ? 32 : 28
        var cursor = headerSize
        var dependencies: [DylibDependencyEntry] = []
        var sections: [DylibSectionEntropy] = []
        var installName: String? = nil
        var platform: String? = nil
        var minimumOS: String? = nil
        var sdkVersion: String? = nil
        var uuid = ""
        var rpaths: [String] = []
        var cryptid: UInt32 = 0
        var hasSignature = false
        var symtabOffset: UInt32? = nil
        var symtabCount: UInt32 = 0
        var stringOffset: UInt32? = nil
        var stringSize: UInt32 = 0

        for _ in 0..<Int(min(ncmds, UInt32(8192))) {
            guard cursor + 8 <= sliceBytes.count else { break }
            var commandReader = ByteReader(sliceBytes)
            commandReader.seek(cursor)
            let cmd = read32(&commandReader)
            let cmdSize = read32(&commandReader)
            guard cmdSize >= 8, cursor + Int(cmdSize) <= sliceBytes.count else { break }

            switch cmd {
            case 0x19, 0x1: // LC_SEGMENT_64 / LC_SEGMENT
                let is64Segment = cmd == 0x19
                let segmentHeaderSize = is64Segment ? 72 : 56
                let sectionEntrySize = is64Segment ? 80 : 68
                guard cmdSize >= UInt32(segmentHeaderSize) else { break }
                let segName = cString(sliceBytes, at: cursor + 8, max: 16)
                var nr = ByteReader(sliceBytes)
                nr.seek(cursor + (is64Segment ? 64 : 48))
                let nsects = read32(&nr)
                var sectionCursor = cursor + segmentHeaderSize
                for _ in 0..<Int(min(nsects, 512)) {
                    guard sectionCursor + sectionEntrySize <= sliceBytes.count else { break }
                    let sectName = cString(sliceBytes, at: sectionCursor, max: 16)
                    let sectSeg = cString(sliceBytes, at: sectionCursor + 16, max: 16)
                    var sr = ByteReader(sliceBytes)
                    if is64Segment {
                        sr.seek(sectionCursor + 40)
                        let size = read64(&sr)
                        let offset = read32(&sr)
                        sections.append(entropyEntry(segment: sectSeg, section: sectName,
                                                     size: size, offset: UInt64(offset),
                                                     bytes: sliceBytes))
                    } else {
                        sr.seek(sectionCursor + 36)
                        let size = UInt64(read32(&sr))
                        let offset = read32(&sr)
                        sections.append(entropyEntry(segment: sectSeg, section: sectName,
                                                     size: size, offset: UInt64(offset),
                                                     bytes: sliceBytes))
                    }
                    sectionCursor += sectionEntrySize
                }
                _ = segName

            case 0xC, 0xD, 0x20, 0x24, 0x80000018, 0x8000001F, 0x80000023: // dylib 命令族
                guard cmdSize >= 24 else { break }
                var r = ByteReader(sliceBytes)
                r.seek(cursor + 8)
                let nameOffset = read32(&r)
                _ = read32(&r) // timestamp
                let current = read32(&r)
                let compat = read32(&r)
                let path = cString(sliceBytes, at: cursor + Int(nameOffset), max: Int(cmdSize))
                guard !path.isEmpty else { break }
                let kind: DylibDependencyKind
                switch cmd {
                case 0xC: kind = .load
                case 0xD: kind = .identity
                case 0x20: kind = .lazyLoad
                case 0x24, 0x80000023: kind = .upward
                case 0x80000018: kind = .weakLoad
                default: kind = .reexport
                }
                if kind == .identity {
                    installName = path
                } else {
                    let classified = classifyDependency(path)
                    dependencies.append(DylibDependencyEntry(path: path,
                                                             command: kind.rawValue,
                                                             kind: kind,
                                                             currentVersion: MachOParser.versionString(current),
                                                             compatibilityVersion: MachOParser.versionString(compat),
                                                             category: classified.category,
                                                             level: classified.level,
                                                             plain: classified.plain))
                }

            case 0x32: // LC_BUILD_VERSION
                if cmdSize >= 24 {
                    var r = ByteReader(sliceBytes)
                    r.seek(cursor + 8)
                    let platformRaw = read32(&r)
                    let minos = read32(&r)
                    let sdk = read32(&r)
                    platform = MachOParser.platformName(platformRaw)
                    minimumOS = MachOParser.versionString(minos)
                    sdkVersion = MachOParser.versionString(sdk)
                }

            case 0x25, 0x2F, 0x30: // LC_VERSION_MIN_*
                if cmdSize >= 16 {
                    var r = ByteReader(sliceBytes)
                    r.seek(cursor + 8)
                    let version = read32(&r)
                    let sdk = read32(&r)
                    minimumOS = MachOParser.versionString(version)
                    sdkVersion = MachOParser.versionString(sdk)
                    platform = cmd == 0x25 ? "iOS" : (cmd == 0x2F ? "tvOS" : "watchOS")
                }

            case 0x1B: // LC_UUID
                if cmdSize >= 24, cursor + 24 <= sliceBytes.count {
                    uuid = UUIDTools.format(Array(sliceBytes[(cursor + 8)..<(cursor + 24)]))
                }

            case 0x8000001C: // LC_RPATH
                if cmdSize >= 12 {
                    var r = ByteReader(sliceBytes)
                    r.seek(cursor + 8)
                    let pathOffset = read32(&r)
                    let path = cString(sliceBytes, at: cursor + Int(pathOffset), max: Int(cmdSize))
                    if !path.isEmpty { rpaths.append(path) }
                }

            case 0x21, 0x2C: // LC_ENCRYPTION_INFO(_64)
                if cmdSize >= 20 {
                    var r = ByteReader(sliceBytes)
                    r.seek(cursor + 16)
                    cryptid = read32(&r)
                }

            case 0x1D: // LC_CODE_SIGNATURE
                if cmdSize >= 16 {
                    var r = ByteReader(sliceBytes)
                    r.seek(cursor + 8)
                    let offset = read32(&r)
                    let size = read32(&r)
                    hasSignature = offset > 0 && size > 0
                }

            case 0x2: // LC_SYMTAB
                if cmdSize >= 24 {
                    var r = ByteReader(sliceBytes)
                    r.seek(cursor + 8)
                    symtabOffset = read32(&r)
                    symtabCount = read32(&r)
                    stringOffset = read32(&r)
                    stringSize = read32(&r)
                }

            default:
                break
            }
            cursor += Int(cmdSize)
        }

        // 符号表
        var symbolNames: [String] = []
        var importedCount = 0
        var exportedCount = 0
        var swiftCount = 0
        var objcClassCount = 0
        if let symoff = symtabOffset, let stroff = stringOffset, symtabCount > 0 {
            let entrySize = is64 ? 16 : 12
            let maxCount = min(Int(symtabCount), 80_000)
            for index in 0..<maxCount {
                let entryStart = Int(symoff) + index * entrySize
                guard entryStart + entrySize <= sliceBytes.count else { break }
                var r = ByteReader(sliceBytes)
                r.seek(entryStart)
                let strx = read32(&r)
                let typeRaw = r.u8() ?? 0
                _ = r.u8() // n_sect
                _ = r.u16le() // n_desc
                let nameStart = Int(stroff) + Int(strx)
                guard nameStart > 0, nameStart < sliceBytes.count else { continue }
                let name = cString(sliceBytes, at: nameStart, max: Int(stringSize) > 0 ? min(Int(stringSize), 4096) : 4096)
                guard !name.isEmpty else { continue }
                let kind = MachOAdvanced.classify(typeRaw: typeRaw)
                if kind == .imported { importedCount += 1 }
                if kind == .exported { exportedCount += 1 }
                if name.hasPrefix("_$s") || name.hasPrefix("$s") || name.hasPrefix("_$S") || name.hasPrefix("$S") {
                    swiftCount += 1
                }
                if name.hasPrefix("_OBJC_CLASS_$_") || name.hasPrefix("OBJC_CLASS_$_") {
                    objcClassCount += 1
                }
                if symbolNames.count < 40_000 {
                    symbolNames.append(name)
                }
            }
        }

        let note: String
        if fileType == 6 {
            note = "动态库（DYLIB）：被别的可执行文件加载后才运行。"
        } else if fileType == 8 {
            note = "Bundle 插件（BUNDLE）：注入 App 的另一种常见形式，本质同样是动态库。"
        } else if fileType == 2 {
            note = "这是可执行文件（EXECUTE），不是 .dylib。它自己就能启动，也能被 dlopen 起进程。"
        } else {
            note = "类型是 \(MachOParser.fileTypeName(fileType))，不是标准的动态库。"
        }

        let report = DylibSliceReport(arch: MachOParser.archName(cpuType: cpuType, cpuSubtype: cpuSubtype),
                                      cpuType: cpuType,
                                      cpuSubtype: cpuSubtype,
                                      fileType: MachOParser.fileTypeName(fileType),
                                      fileTypeRaw: fileType,
                                      is64Bit: is64,
                                      platform: platform,
                                      minimumOS: minimumOS,
                                      sdkVersion: sdkVersion,
                                      uuid: uuid,
                                      installName: installName,
                                      flags: flags,
                                      cryptid: cryptid,
                                      hasCodeSignature: hasSignature,
                                      rpaths: rpaths,
                                      sections: sections,
                                      symbolCount: Int(symtabCount),
                                      importedCount: importedCount,
                                      exportedCount: exportedCount,
                                      swiftSymbolCount: swiftCount,
                                      objcClassCount: objcClassCount,
                                      sizeBytes: slice.size,
                                      note: note)
        return SliceParse(report: report, dependencies: dependencies, symbolNames: symbolNames)
    }

    // MARK: 区段熵

    private static func entropyEntry(segment: String,
                                     section: String,
                                     size: UInt64,
                                     offset: UInt64,
                                     bytes: [UInt8]) -> DylibSectionEntropy {
        let sampleLimit = 262_144
        var sample: [UInt8] = []
        let start = Int(offset)
        if start > 0, start < bytes.count, size >= 64 {
            let length = Int(min(size, UInt64(sampleLimit)))
            let end = min(bytes.count, start + length)
            if end > start {
                sample = Array(bytes[start..<end])
            }
        }
        let entropy = shannonEntropy(sample)
        var level = DebRiskLevel.green
        var note = "熵值正常，像普通的代码或数据段。"
        if sample.count >= 8_192 {
            if entropy >= 7.40 {
                level = .red
                note = "熵极高，接近加密或压缩数据的水平：常见于加壳、加密载荷、或内嵌大块二进制载荷。"
            } else if entropy >= 7.00 {
                level = .yellow
                note = "熵偏高：可能是压缩过的资源、加密表，也可能是混淆过的代码段。"
            }
        } else if sample.isEmpty {
            note = "这个区段不在文件里（只占地址空间），没法算熵。"
        }
        return DylibSectionEntropy(segment: segment,
                                   section: section,
                                   size: size,
                                   offset: offset,
                                   entropy: entropy,
                                   level: level,
                                   note: note)
    }

    static func shannonEntropy(_ bytes: [UInt8]) -> Double {
        guard !bytes.isEmpty else { return 0 }
        var counts = [Int](repeating: 0, count: 256)
        for byte in bytes { counts[Int(byte)] += 1 }
        let total = Double(bytes.count)
        var entropy = 0.0
        for count in counts where count > 0 {
            let p = Double(count) / total
            entropy -= p * log2Value(p)
        }
        return entropy
    }

    /// 纯 Swift 的 log2：不依赖各平台 C 数学库，iOS 与 Linux 测试跑出同样的值。
    static func log2Value(_ x: Double) -> Double {
        guard x > 0 else { return 0 }
        var value = x
        var exponent = 0.0
        while value >= 2.0 { value /= 2.0; exponent += 1 }
        while value < 1.0 { value *= 2.0; exponent -= 1 }
        let z = (value - 1) / (value + 1)
        let z2 = z * z
        var term = z
        var sum = 0.0
        var divisor = 1.0
        for _ in 0..<14 {
            sum += term / divisor
            term *= z2
            divisor += 2
        }
        return exponent + (2.0 * sum) / 0.6931471805599453
    }

    // MARK: 依赖分类

    private static func classifyDependency(_ path: String) -> (category: DylibDependencyCategory, level: DebRiskLevel, plain: String) {
        let lower = path.lowercased()

        if lower.hasPrefix("/system/") || lower.hasPrefix("/usr/lib/") || lower.hasPrefix("/usr/libexec/") {
            return (.system, .green, "iOS 自带或系统运行时库，正常 App 也这样链接，不构成风险。")
        }
        if lower.contains("/var/jb/") {
            return (.jailbreakPath, .yellow, "rootless 越狱的影子根目录（/var/jb）：说明这是给越狱环境用的库。")
        }
        if lower.contains("/library/mobilesubstrate/") || lower.contains("cydiasubstrate") || lower.contains("cydia substrate") {
            return (.jailbreakFramework, .yellow, "CydiaSubstrate 是越狱插件的注入底座：把插件挂进目标 App 的进程里，这是插件的常规加载方式。")
        }
        if lower.contains("substitute") || lower.contains("libhooker") || lower.contains("ellekit") {
            return (.jailbreakFramework, .yellow, "Substitute / libhooker / ElleKit 是新一代越狱的注入与 Hook 运行时，属于插件生态的正常依赖。")
        }
        if lower.contains("cepheid") {
            return (.jailbreakFramework, .yellow, "Cephei 是越狱生态里的设置面板框架，插件用它做偏好页；本身不是恶意代码。")
        }
        if lower.contains("/library/frameworks/") || lower.contains("/library/preferenceloader/") {
            return (.jailbreakFramework, .yellow, "写在越狱私有目录 /Library 下：App Store 应用不允许装在这里，只有越狱插件会这么放。")
        }
        if lower.contains("/private/var/mobile/media/") || lower.contains("/var/mobile/media/") || lower.contains("/tmp/") {
            return (.privatePath, .red, "从 /var/mobile/Media 或 /tmp 这类可写目录加载代码：正式发行的库不会这么做，这是「先下载再加载」的典型落点。")
        }
        if lower.hasPrefix("@rpath") || lower.hasPrefix("@executable_path") || lower.hasPrefix("@loader_path") {
            return (.relative, .green, "包内相对路径：实际文件跟着宿主 App 走，属于正常打包方式。")
        }
        if lower.contains(".framework/") {
            return (.thirdParty, .green, "第三方框架：随 App 一起分发，具体看这个框架是谁的。")
        }
        return (.thirdParty, .green, "第三方库：不属于系统库，来源需要和其他证据一起看。")
    }

    private static func dedupeDependencies(_ list: [DylibDependencyEntry]) -> [DylibDependencyEntry] {
        var seen = Set<String>()
        var result: [DylibDependencyEntry] = []
        for entry in list {
            let key = entry.command + "|" + entry.path
            if seen.insert(key).inserted {
                result.append(entry)
            }
        }
        return result.sorted { left, right in
            let order: [DebRiskLevel: Int] = [.red: 0, .yellow: 1, .green: 2]
            let leftRank = order[left.level] ?? 3
            let rightRank = order[right.level] ?? 3
            if leftRank != rightRank { return leftRank < rightRank }
            return left.path < right.path
        }
    }

    // MARK: 字符串

    static func printableStrings(_ bytes: [UInt8],
                                 minLength: Int,
                                 limit: Int,
                                 maxCount: Int) -> [String] {
        var strings: [String] = []
        var current: [UInt8] = []
        let end = min(bytes.count, limit)
        for index in 0..<end {
            let byte = bytes[index]
            if byte >= 32 && byte < 127 {
                current.append(byte)
            } else {
                if current.count >= minLength, let text = String(bytes: current, encoding: .utf8) {
                    strings.append(text)
                    if strings.count >= maxCount { return strings }
                }
                current.removeAll(keepingCapacity: true)
            }
        }
        if current.count >= minLength, let text = String(bytes: current, encoding: .utf8) {
            strings.append(text)
        }
        return strings
    }

    // MARK: Hook 特征

    private struct HookRule {
        let token: String
        let name: String
        let family: String
        let level: DebRiskLevel
        let plain: String
    }

    private static let hookRules: [HookRule] = [
        HookRule(token: "mshookmessageex", name: "MSHookMessageEx", family: "Substrate", level: .yellow,
                 plain: "Substrate 的 Objective-C 方法挂钩：把某个方法的实现换成自己的。插件最常用的手段，本身不代表恶意。"),
        HookRule(token: "mshookfunction", name: "MSHookFunction", family: "Substrate", level: .yellow,
                 plain: "Substrate 的 C 函数挂钩：直接改函数开头的机器码。能力强，也容易出兼容问题。"),
        HookRule(token: "mshookivar", name: "MSHookIvar", family: "Substrate", level: .yellow,
                 plain: "读写目标对象里本不该公开的成员变量，常见于改界面、改数值。"),
        HookRule(token: "rebind_symbols", name: "rebind_symbols", family: "fishhook", level: .yellow,
                 plain: "fishhook 的路标函数：运行时把系统函数的指针指向自己的实现。统计 SDK 与恶意代码都会用。"),
        HookRule(token: "fishhook", name: "fishhook", family: "fishhook", level: .yellow,
                 plain: "著名开源库 fishhook：劫持 C 函数。用它可以静默改网络、文件、时间等系统调用。"),
        HookRule(token: "method_exchangeimplementations", name: "method_exchangeImplementations", family: "Objective-C 运行时", level: .yellow,
                 plain: "直接用 ObjC 运行时交换两个方法的实现，不需要 Substrate 也能挂钩。"),
        HookRule(token: "class_replacemethod", name: "class_replaceMethod", family: "Objective-C 运行时", level: .yellow,
                 plain: "运行时替换某个类的方法实现：改行为、加埋点、绕检测都这么做。"),
        HookRule(token: "dobbyhook", name: "DobbyHook", family: "Dobby", level: .red,
                 plain: "Dobby 是内联 Hook 工具，常出现在外挂、破解和作弊库里；正规插件几乎不需要它。"),
        HookRule(token: "dobby", name: "Dobby", family: "Dobby", level: .red,
                 plain: "内联 Hook 工具包的特征串。它把函数开头几字节改成跳转，隐蔽性比 Substrate 更强。"),
        HookRule(token: "frida", name: "Frida", family: "Frida", level: .red,
                 plain: "Frida 是动态插桩框架：可以随时注入脚本读内存、改逻辑。被恶意利用时可以完全接管 App。"),
        HookRule(token: "gum_init_embedded", name: "Frida Gum", family: "Frida", level: .red,
                 plain: "Frida 的内嵌运行时（Gum）：意味着这个库里自带了一套注入引擎。"),
        HookRule(token: "_logos_method", name: "Logos 方法", family: "Logos", level: .yellow,
                 plain: "Logos 是写越狱插件的语法糖，编译后会留下 _logos_method 这类符号：说明它是用 Theos / Logos 编出来的插件。"),
        HookRule(token: "logoslocalinit", name: "Logos 初始化", family: "Logos", level: .yellow,
                 plain: "Logos 的构造函数入口：插件加载时自动注册所有挂钩。"),
        HookRule(token: "%hook", name: "%hook 源码残留", family: "Logos", level: .yellow,
                 plain: "二进制里还留着 Logos 源码关键字，说明编译时没做剥离，能大致还原作者的意图。"),
        HookRule(token: "jailbreak", name: "越狱检测", family: "越狱检测", level: .yellow,
                 plain: "会判断设备是否越狱。App 用它做风控，插件用它绕过风控——同一段能力，两种用途。"),
        HookRule(token: "pt_deny_attach", name: "PT_DENY_ATTACH", family: "反调试", level: .yellow,
                 plain: "禁止调试器附加：想藏住自己行为的程序常用，普通库没必要。"),
        HookRule(token: "mprotect", name: "mprotect", family: "改内存权限", level: .yellow,
                 plain: "把只读的代码页改成可写：内联 Hook 和自修改代码的前提动作。"),
        HookRule(token: "vm_protect", name: "vm_protect", family: "改内存权限", level: .yellow,
                 plain: "修改内存页保护属性，同上：常用于运行时代码补丁。")
    ]

    private static func detectHooks(symbolNames: [String], strings: [String]) -> [DylibHookFinding] {
        let symbolLower = symbolNames.map { $0.lowercased() }
        let stringLower = strings.map { $0.lowercased() }
        var findings: [DylibHookFinding] = []
        for rule in hookRules {
            var evidence: String?
            if let hit = symbolLower.first(where: { $0.contains(rule.token) }) {
                let index = symbolLower.firstIndex(of: hit) ?? 0
                evidence = "符号 " + symbolNames[min(index, max(0, symbolNames.count - 1))]
            }
            if evidence == nil, let hit = stringLower.first(where: { $0.contains(rule.token) }) {
                let index = stringLower.firstIndex(of: hit) ?? 0
                evidence = "字符串「" + trimmed(strings[min(index, max(0, strings.count - 1))]) + "」"
            }
            guard let hit = evidence else { continue }
            findings.append(DylibHookFinding(name: rule.name,
                                             family: rule.family,
                                             level: rule.level,
                                             evidence: hit,
                                             plain: rule.plain))
        }
        // 同一族只留最强的一条，避免 MSHookMessageEx + MSHookFunction 重复刷屏
        var seenFamilies = Set<String>()
        var filtered: [DylibHookFinding] = []
        for finding in findings.sorted(by: { $0.level > $1.level }) {
            if seenFamilies.insert(finding.family).inserted {
                filtered.append(finding)
            }
        }
        return filtered
    }

    // MARK: 敏感行为

    private struct PrivacyRule {
        let area: String
        let title: String
        let level: DebRiskLevel
        let tokens: [String]
        let plain: String
    }

    private static let privacyRules: [PrivacyRule] = [
        PrivacyRule(area: "钥匙串", title: "读写钥匙串", level: .yellow,
                    tokens: ["secitemcopymatching", "secitemadd", "secitemupdate", "secitemdelete", "ksecclass"],
                    plain: "钥匙串里存着登录令牌、Wi-Fi 密码、部分 App 的密码。读钥匙串是能力，不是罪证：很多正常 App 靠它保持登录。"),
        PrivacyRule(area: "剪贴板", title: "读写剪贴板", level: .yellow,
                    tokens: ["uipasteboard", "generalpasteboard", "pasteboard"],
                    plain: "剪贴板里常是你刚复制的密码、验证码、链接。iOS 读剪贴板通常有提示，但插件可以绕过提示静默读取。"),
        PrivacyRule(area: "通讯录", title: "读取通讯录", level: .yellow,
                    tokens: ["cncontactstore", "cncontact", "abaddressbook", "abrecordcopyvalue"],
                    plain: "通讯录包含联系人姓名和号码，是社工与诈骗最值钱的数据之一。"),
        PrivacyRule(area: "相册", title: "访问相册", level: .yellow,
                    tokens: ["phphotolibrary", "phasset", "phfetchresult", "uiimagewritetosavedphotosalbum"],
                    plain: "相册里可能有证件照、截图、聊天记录截图。"),
        PrivacyRule(area: "定位", title: "获取定位", level: .yellow,
                    tokens: ["cllocationmanager", "startupdatinglocation", "cllocation", "requestwheninuseauthorization"],
                    plain: "定位数据能还原你的住址、上班路线和作息。"),
        PrivacyRule(area: "相机", title: "调用相机", level: .yellow,
                    tokens: ["avcapturedevice", "avcapturesession", "avcapturephotooutput"],
                    plain: "能开相机就意味着能在你不知情时取画面——前提是宿主 App 有相机权限。"),
        PrivacyRule(area: "麦克风", title: "调用麦克风", level: .yellow,
                    tokens: ["avaudiorecorder", "avaudiosession", "requestrecordpermission", "avaudioengine"],
                    plain: "录音相关 API：语音输入、通话录音、环境采集都会用到。"),
        PrivacyRule(area: "动态加载", title: "运行时加载代码", level: .yellow,
                    tokens: ["dlopen", "dlsym"],
                    plain: "真正执行的代码可能不在这个文件里，而是运行时才去加载。静态看包看不全，这是最需要留意的一类能力。"),
        PrivacyRule(area: "启动进程", title: "启动其他程序", level: .yellow,
                    tokens: ["posix_spawn", "execve", "popen", "system(", "nstask"],
                    plain: "能拉起别的可执行文件：配合下载来的内容就能做任意事。"),
        PrivacyRule(area: "越狱路径", title: "引用越狱环境路径", level: .yellow,
                    tokens: ["/var/jb/", "/library/mobilesubstrate", "/var/lib/dpkg", "/applications/cydia.app", "/usr/lib/substitute"],
                    plain: "读写越狱环境特有的目录：这是越狱插件的工作方式，同时也说明它只能在越狱设备上跑。"),
        PrivacyRule(area: "隐藏目录", title: "指向可写隐藏目录", level: .red,
                    tokens: ["/private/var/mobile/media", "/var/mobile/media/"],
                    plain: "把代码或数据放到 /var/mobile/Media 这类用户可写目录，是「先落地再加载」的典型手法，正式库极少这么做。（普通的 /tmp 临时文件不算。）"),
        PrivacyRule(area: "注入桌面", title: "针对 SpringBoard", level: .yellow,
                    tokens: ["springboard", "com.apple.springboard"],
                    plain: "把代码挂进桌面进程：改图标、改通知、改截图行为都要走这条路，属于插件常规操作。"),
        PrivacyRule(area: "凭据", title: "出现凭据相关字样", level: .yellow,
                    tokens: ["authorization", "bearer ", "password", "passwd", "cookie", "access_token"],
                    plain: "二进制里出现 token / 密码 / Cookie 字样：可能只是拼 HTTP 头，也可能是收集登录态，需要看上下文。"),
        PrivacyRule(area: "验证码", title: "涉及短信验证码", level: .yellow,
                    tokens: ["验证码", "verification code", "smscode", "onetimecode"],
                    plain: "验证码是转账与登录的最后一道门。任何自动读取验证码的组件都值得多问一句为什么。")
    ]

    private static func detectPrivacy(symbolNames: [String], strings: [String]) -> [DylibPrivacyFinding] {
        let haystack = (symbolNames + strings).map { $0.lowercased() }
        let original = symbolNames + strings
        var findings: [DylibPrivacyFinding] = []
        for rule in privacyRules {
            var apis: [String] = []
            for token in rule.tokens {
                if let index = haystack.firstIndex(where: { $0.contains(token) }) {
                    let raw = trimmed(original[index])
                    if !apis.contains(raw) { apis.append(raw) }
                }
                if apis.count >= 3 { break }
            }
            guard !apis.isEmpty else { continue }
            findings.append(DylibPrivacyFinding(area: rule.area,
                                                title: rule.title,
                                                level: rule.level,
                                                apis: apis,
                                                plain: rule.plain))
        }
        return findings.sorted { $0.level > $1.level }
    }

    // MARK: 外联线索

    private static let domainTLDs: Set<String> = [
        "com", "net", "org", "io", "cn", "xyz", "top", "me", "cc", "ru", "info", "biz",
        "site", "online", "club", "vip", "tk", "ml", "ga", "gq", "cf", "shop", "store",
        "link", "live", "fun", "space", "website", "press", "host", "cloud", "tech", "ai",
        "app", "dev", "co", "tv", "us", "uk", "jp", "kr", "de", "fr", "ca", "au", "in",
        "br", "nl", "se", "no", "fi", "pl", "it", "es", "ch", "at", "be", "dk", "cz",
        "gr", "pt", "ro", "hu", "tr", "il", "ae", "sa", "sg", "hk", "tw", "my", "th",
        "vn", "id", "ph", "nz", "za", "mx", "ar", "cl", "pe", "gg", "so", "ly", "to",
        "ws", "mobi", "name", "pro", "asia", "work", "life", "world", "today", "news"
    ]

    private static func detectEndpoints(strings: [String]) -> [DylibEndpoint] {
        var urls: [String] = []
        var ips: [String] = []
        var domains: [String] = []
        var bundles: [String] = []

        let urlRegex = try? NSRegularExpression(pattern: "https?://[A-Za-z0-9\\-._~:/?#\\[\\]@!$&'()*+,;=%]{1,240}",
                                                options: [])
        let ipRegex = try? NSRegularExpression(pattern: "\\b(?:(?:25[0-5]|2[0-4][0-9]|1?[0-9]{1,2})\\.){3}(?:25[0-5]|2[0-4][0-9]|1?[0-9]{1,2})\\b",
                                               options: [])
        let hostRegex = try? NSRegularExpression(pattern: "^[a-z0-9](?:[a-z0-9\\-]{0,62}[a-z0-9])?(?:\\.[a-z0-9](?:[a-z0-9\\-]{0,62}[a-z0-9])?)+$",
                                                 options: [.caseInsensitive])

        for raw in strings {
            let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard text.count >= 5, text.count <= 300 else { continue }
            let lower = text.lowercased()
            if lower.contains("com.") && !lower.contains("://") && urlRegex?.firstMatch(in: text, options: [], range: NSRange(text.startIndex..<text.endIndex, in: text)) == nil {
                if looksLikeBundleID(text), !bundles.contains(text), bundles.count < 12 {
                    bundles.append(text)
                }
            }
            if urls.count < 30, let regex = urlRegex {
                let range = NSRange(text.startIndex..<text.endIndex, in: text)
                if let match = regex.firstMatch(in: text, options: [], range: range),
                   let matchRange = Range(match.range, in: text) {
                    let value = String(text[matchRange])
                    if !urls.contains(value) {
                        urls.append(value)
                    }
                }
            }
            if ips.count < 20, let regex = ipRegex {
                let range = NSRange(text.startIndex..<text.endIndex, in: text)
                if let match = regex.firstMatch(in: text, options: [], range: range),
                   let matchRange = Range(match.range, in: text) {
                    let value = String(text[matchRange])
                    if isRoutableIP(value), !ips.contains(value) {
                        ips.append(value)
                    }
                }
            }
            if domains.count < 40, let regex = hostRegex {
                let range = NSRange(text.startIndex..<text.endIndex, in: text)
                if regex.firstMatch(in: text, options: [], range: range) != nil,
                   !text.contains(" "),
                   text.split(separator: ".").count >= 2,
                   isLikelyDomain(text),
                   !domains.contains(lower) {
                    domains.append(lower)
                }
            }
        }

        var result: [DylibEndpoint] = []
        for value in urls {
            result.append(DylibEndpoint(kind: .url,
                                        value: value,
                                        level: .yellow,
                                        note: hasSuspiciousPath(value)
                                            ? "网址路径像上报 / 下载接口，配合敏感 API 一起出现时要多看一眼。"
                                            : "库里写死了网址：可能只是配置、帮助链接或日志上报地址。"))
        }
        for value in ips {
            result.append(DylibEndpoint(kind: .ip,
                                        value: value,
                                        level: .red,
                                        note: "硬编码 IP：绕过域名封锁、隐藏服务器归属时的常用写法，是最值得停下来核对的一条。"))
        }
        for value in domains where !urls.contains(where: { $0.lowercased().contains(value) }) {
            result.append(DylibEndpoint(kind: .domain,
                                        value: value,
                                        level: .yellow,
                                        note: systemDomainNote(value)))
        }
        for value in bundles {
            result.append(DylibEndpoint(kind: .bundleID,
                                        value: value,
                                        level: .green,
                                        note: "Bundle ID：说明它关心哪个 App（注入目标或做判断用），不是外联地址。"))
        }
        return result
    }

    private static func looksLikeBundleID(_ text: String) -> Bool {
        guard !text.contains(" "), !text.contains("/"), text.contains(".") else { return false }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-_")
        guard text.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return false }
        let parts = text.split(separator: ".")
        guard parts.count >= 3, parts.count <= 8 else { return false }
        return parts.first.map { $0.lowercased() == "com" || $0.lowercased() == "org" || $0.lowercased() == "net" } ?? false
    }

    private static func isLikelyDomain(_ text: String) -> Bool {
        let parts = text.lowercased().split(separator: ".")
        guard parts.count >= 2, parts.count <= 6 else { return false }
        guard let tld = parts.last.map(String.init), domainTLDs.contains(tld) else { return false }
        // 排除苹果自身的 Bundle ID 与系统路径
        let lower = text.lowercased()
        if lower.hasPrefix("com.apple.") || lower.hasPrefix("com.google.") { return false }
        if lower.contains("ns") && !lower.contains(".") { return false }
        return true
    }

    private static func isRoutableIP(_ value: String) -> Bool {
        let parts = value.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4 else { return false }
        if parts[0] == 0 || parts[0] == 127 { return false }
        if parts[0] == 255 && parts[1] == 255 { return false }
        if parts[0] == 169 && parts[1] == 254 { return false }
        // 1.0.0.x 这类是 iOS SDK 里的版本字符串误报
        if parts[0] == 1 && parts[1] == 0 && parts[2] == 0 { return false }
        return true
    }

    private static func hasSuspiciousPath(_ url: String) -> Bool {
        let lower = url.lowercased()
        let keywords = ["/report", "/upload", "/collect", "/beacon", "/gate", "/track",
                        "/log", "/push", "/device", "/install", "/stat", "/statistics", "/crash"]
        return keywords.contains { lower.contains($0) }
    }

    private static func systemDomainNote(_ value: String) -> String {
        let lower = value.lowercased()
        if lower.hasSuffix("apple.com") || lower.contains("icloud") || lower.contains("mzstatic") {
            return "苹果自家域名：多半是系统框架自带的字符串，不是这个库自己的服务器。"
        }
        if lower.contains("google") || lower.contains("facebook") || lower.contains("firebase") {
            return "常见第三方服务域名：属于 SDK 自带，用来确认它集成了谁的统计或广告。"
        }
        return "库里写死的域名：可能只是 SDK 配置或帮助链接，也可能是上报地址。"
    }

    // MARK: 风险分项

    private static func buildRisk(slices: [DylibSliceReport],
                                  dependencies: [DylibDependencyEntry],
                                  hooks: [DylibHookFinding],
                                  privacy: [DylibPrivacyFinding],
                                  endpoints: [DylibEndpoint],
                                  stringCount: Int,
                                  fileSize: Int) -> [DylibRiskDimension] {
        var dimensions: [DylibRiskDimension] = []

        // 1. 结构
        var structureLevel = DebRiskLevel.green
        var structurePoints: [String] = []
        for slice in slices {
            structurePoints.append("\(slice.arch) · \(slice.fileType) · \(slice.platformLine)")
            if slice.fileTypeRaw != 6 && slice.fileTypeRaw != 8 {
                structureLevel = max(structureLevel, .yellow)
            }
            if slice.cryptid != 0 {
                structureLevel = max(structureLevel, .yellow)
                structurePoints.append("\(slice.arch)：带加密头（cryptid = \(slice.cryptid)），正文可能是加密的，静态看不到真实代码。")
            }
            if !slice.hasCodeSignature {
                structurePoints.append("\(slice.arch)：没有代码签名块。自签或越狱环境的库常见如此，不算异常，但没法验证作者。")
            }
            if slice.arch == "x86_64" || slice.arch == "i386" {
                structureLevel = max(structureLevel, .yellow)
                structurePoints.append("\(slice.arch)：模拟器切片，装不到真机上。")
            }
        }
        if slices.count > 1 {
            structurePoints.append("胖二进制：一个文件里有 \(slices.count) 个切片（\(slices.map { $0.arch }.joined(separator: " + "))）。")
        }
        let structureSummary = structureLevel == .green
            ? "头部与加载命令完整，解析出 \(slices.count) 个切片。"
            : "结构上有需要留意的地方，见下面几条。"

        // 2. 依赖链
        let jailbreakDeps = dependencies.filter { $0.isJailbreak }
        let hiddenDeps = dependencies.filter { $0.category == .privatePath }
        var dependencyLevel = DebRiskLevel.green
        if !jailbreakDeps.isEmpty { dependencyLevel = .yellow }
        if !hiddenDeps.isEmpty { dependencyLevel = .red }
        var dependencyPoints: [String] = []
        if jailbreakDeps.isEmpty && hiddenDeps.isEmpty {
            dependencyPoints.append("全部 \(dependencies.count) 个依赖都是系统库或包内相对路径，没有越狱注入框架。")
        }
        for dep in jailbreakDeps.prefix(6) {
            dependencyPoints.append("\(dep.command) \(dep.path) —— \(dep.plain)")
        }
        for dep in hiddenDeps.prefix(4) {
            dependencyPoints.append("\(dep.command) \(dep.path) —— \(dep.plain)")
        }
        let dependencySummary = jailbreakDeps.isEmpty && hiddenDeps.isEmpty
            ? "依赖的都是系统库，不依赖任何注入框架。"
            : "\(jailbreakDeps.count) 个越狱注入框架依赖\(hiddenDeps.isEmpty ? "" : "，另有 \(hiddenDeps.count) 个可疑路径")。"

        // 3. 注入与 Hook
        let hookLevel = DebRiskLevel.worst(hooks.map { $0.level })
        var hookPoints: [String] = []
        if hooks.isEmpty {
            hookPoints.append("没有发现 Substrate / fishhook / Dobby / Frida / Logos 的符号或字符串。")
        }
        for hook in hooks.prefix(8) {
            hookPoints.append("\(hook.name)（\(hook.family)）：\(hook.plain)")
        }
        let hookSummary = hooks.isEmpty
            ? "没发现 Hook 框架的痕迹。"
            : "\(hooks.count) 处 Hook 特征，最强的一条是 \(hooks.first?.name ?? "—")。"

        // 4. 敏感行为
        let privacyLevel = DebRiskLevel.worst(privacy.map { $0.level })
        var privacyPoints: [String] = []
        if privacy.isEmpty {
            privacyPoints.append("没有命中钥匙串、剪贴板、通讯录、相册、定位、相机、麦克风等敏感 API。")
        }
        for item in privacy.prefix(10) {
            privacyPoints.append("\(item.area)：命中 \(item.apis.prefix(2).joined(separator: "、"))。\(item.plain)")
        }
        let privacySummary = privacy.isEmpty
            ? "没有碰到隐私相关的系统能力。"
            : "命中 \(privacy.count) 类敏感能力：\(privacy.prefix(4).map { $0.area }.joined(separator: "、"))。"

        // 5. 外联线索
        let networkItems = endpoints.filter { $0.kind != .bundleID }
        let endpointLevel = DebRiskLevel.worst(networkItems.map { $0.level })
        var endpointPoints: [String] = []
        if networkItems.isEmpty {
            endpointPoints.append("字符串里没有网址、域名或 IP。")
        }
        let ipCount = endpoints.filter { $0.kind == .ip }.count
        let urlCount = endpoints.filter { $0.kind == .url }.count
        let domainCount = endpoints.filter { $0.kind == .domain }.count
        if urlCount > 0 { endpointPoints.append("\(urlCount) 个网址：\(endpoints.filter { $0.kind == .url }.prefix(3).map { $0.value }.joined(separator: "  "))") }
        if domainCount > 0 { endpointPoints.append("\(domainCount) 个域名：\(endpoints.filter { $0.kind == .domain }.prefix(4).map { $0.value }.joined(separator: "  "))") }
        if ipCount > 0 { endpointPoints.append("\(ipCount) 个硬编码 IP：\(endpoints.filter { $0.kind == .ip }.prefix(3).map { $0.value }.joined(separator: "  "))") }
        if endpointLevel == .green {
            endpointPoints.append("没有硬编码地址，这个库看起来不自己联网。")
        }
        let endpointSummary = networkItems.isEmpty
            ? "没有任何外联地址。"
            : "\(networkItems.count) 条外联线索\(ipCount > 0 ? "（含硬编码 IP）" : "（只有域名 / 网址）")。"

        // 6. 加壳与混淆
        let worstSection = slices.compactMap { $0.highestSectionEntropy }.max { $0.entropy < $1.entropy }
        var packingLevel = DebRiskLevel.worst(slices.flatMap { $0.sections.map { $0.level } })
        var packingPoints: [String] = []
        if let section = worstSection {
            packingPoints.append("最高熵的区段是 \(section.title)（\(Humanize.byteString(section.size))，熵 \(String(format: "%.2f", section.entropy)) / 8.00）。")
            if section.level != .green {
                packingPoints.append(section.note)
            }
        }
        if fileSize > 65_536 && stringCount < 120 {
            packingLevel = max(packingLevel, .yellow)
            packingPoints.append("文件 \(Humanize.byteString(UInt64(fileSize)))，可读字符串只有 \(stringCount) 条：比例偏低，可能被加密或混淆过。")
        }
        if packingLevel == .green {
            packingPoints.append("区段熵都在正常范围，没有加壳或加密的迹象。")
        }
        let packingSummary = packingLevel == .green
            ? "代码与数据段的熵正常，没有加壳痕迹。"
            : "有区段的熵偏高，存在加壳或混淆的可能。"

        dimensions.append(DylibRiskDimension(key: "structure",
                                              name: "结构与签名",
                                              icon: "doc.badge.gearshape",
                                              level: structureLevel,
                                              confidence: confidence(level: structureLevel, count: structureLevel == .green ? 0 : slices.count),
                                              summary: structureSummary,
                                              points: structurePoints))
        dimensions.append(DylibRiskDimension(key: "dependency",
                                              name: "依赖链 / 注入加载",
                                              icon: "shippingbox",
                                              level: dependencyLevel,
                                              confidence: confidence(level: dependencyLevel, count: jailbreakDeps.count + hiddenDeps.count),
                                              summary: dependencySummary,
                                              points: dependencyPoints))
        dimensions.append(DylibRiskDimension(key: "hooks",
                                              name: "Hook 与代码改写",
                                              icon: "arrow.triangle.branch",
                                              level: hookLevel,
                                              confidence: confidence(level: hookLevel, count: hooks.count),
                                              summary: hookSummary,
                                              points: hookPoints))
        dimensions.append(DylibRiskDimension(key: "privacy",
                                              name: "敏感数据与系统能力",
                                              icon: "hand.raised",
                                              level: privacyLevel,
                                              confidence: confidence(level: privacyLevel, count: privacy.count),
                                              summary: privacySummary,
                                              points: privacyPoints))
        dimensions.append(DylibRiskDimension(key: "network",
                                              name: "外联线索",
                                              icon: "arrow.up.right.circle",
                                              level: endpointLevel,
                                              confidence: confidence(level: endpointLevel, count: networkItems.count),
                                              summary: endpointSummary,
                                              points: endpointPoints))
        dimensions.append(DylibRiskDimension(key: "packing",
                                              name: "加壳与混淆",
                                              icon: "square.stack.3d.up.slash",
                                              level: packingLevel,
                                              confidence: confidence(level: packingLevel, count: packingLevel == .green ? 0 : 2),
                                              summary: packingSummary,
                                              points: packingPoints))
        return dimensions
    }

    private static func confidence(level: DebRiskLevel, count: Int) -> Int {
        switch level {
        case .green: return count == 0 ? 92 : 70
        case .yellow: return min(93, 58 + count * 7)
        case .red: return min(97, 74 + count * 5)
        }
    }

    // MARK: 结论

    private static func headline(overall: DebRiskLevel, risk: [DylibRiskDimension]) -> String {
        switch overall {
        case .red:
            let names = risk.filter { $0.level == .red }.map { $0.name }
            return "\(names.count) 个分项出现高危信号：\(names.joined(separator: "、"))"
        case .yellow:
            let names = risk.filter { $0.level == .yellow }.map { $0.name }
            return "需要留意：\(names.joined(separator: "、"))"
        case .green:
            return "六个分项都没发现注入、窃取或外联的痕迹"
        }
    }

    private static func verdict(overall: DebRiskLevel,
                                risk: [DylibRiskDimension],
                                hooks: [DylibHookFinding],
                                privacy: [DylibPrivacyFinding],
                                endpoints: [DylibEndpoint],
                                slices: [DylibSliceReport],
                                isSample: Bool) -> String {
        var lines: [String] = []
        if isSample {
            lines.append("这是墨匠自带的示例文件（sample-tweak.dylib）：结构是真实合法的 Mach-O 动态库，里面的依赖、符号和字符串都是为了演示检测逻辑而放的，不是可以安装的插件，也不联网。")
        }
        let primary = slices.first(where: { $0.arch == "arm64" || $0.arch == "arm64e" }) ?? slices.first
        let typeText = primary?.isDylib == true ? "动态库" : (primary?.isBundle == true ? "Bundle 插件" : "二进制")
        let jailbreakHooks = hooks.filter { ["Substrate", "Logos", "fishhook", "Objective-C 运行时"].contains($0.family) }.count
        let hookFamilies = Set(hooks.filter { ["Substrate", "Logos", "fishhook", "Objective-C 运行时", "Dobby", "Frida"].contains($0.family) }.map { $0.family }).sorted()

        switch overall {
        case .red:
            let redNames = risk.filter { $0.level == .red }.map { $0.name }
            lines.append("这是一个 \(typeText)，但它在「\(redNames.joined(separator: "、"))」上出现了高危信号。这类特征组合起来，通常意味着它有能力做到「藏代码 + 读数据 + 往外送」，在搞清楚之前不要装进会碰支付、银行、私密照片的 App。")
        case .yellow:
            if jailbreakHooks > 0 {
                let families = hookFamilies.joined(separator: "、")
                lines.append("这是一个 \(typeText)，用的是越狱插件最常见的做法：靠 \(families) 挂钩、\(privacy.isEmpty ? "但没有碰隐私数据" : "同时会碰 \(privacy.prefix(3).map { $0.area }.joined(separator: "、"))")。这是插件的正常形态，不代表恶意——红色才代表「必须停下来」。")
            } else if !privacy.isEmpty {
                lines.append("这是一个 \(typeText)，没有用 Hook，但会调用 \(privacy.prefix(3).map { $0.area }.joined(separator: "、"))等系统能力。第三方 SDK 常这样，判断标准是它有没有把数据传出去。")
            } else if !endpoints.filter({ $0.kind != .bundleID }).isEmpty {
                lines.append("这是一个 \(typeText)，没发现 Hook 和隐私 API，只是字符串里带着网址或域名。静态链接的正常库也会这样，多半是配置或文档链接。")
            } else {
                lines.append("这是一个 \(typeText)，没有 Hook、没有隐私 API，只是结构上有一点要留意（见分项）。")
            }
        case .green:
            lines.append("这是一个 \(typeText)，六个分项都是绿的：没有注入框架依赖、没有 Hook 痕迹、没有敏感 API、没有外联地址，区段熵也正常。它看起来就是一个普通的系统或第三方库。")
        }

        if let section = slices.compactMap({ $0.highestSectionEntropy }).max(by: { $0.entropy < $1.entropy }),
           section.entropy >= 7.0, section.size >= 8_192 {
            lines.append("另外，\(section.title) 的熵到了 \(String(format: "%.2f", section.entropy))：正常编译出来的代码段很少这么高，通常是加壳或内嵌了压缩 / 加密数据。")
        }

        return lines.joined(separator: "\n\n")
    }

    private static func advice(overall: DebRiskLevel,
                              endpoints: [DylibEndpoint],
                              slices: [DylibSliceReport]) -> [String] {
        var lines: [String] = []
        if overall == .red {
            lines.append("先看红色的分项：它们通常能直接决定要不要装。逐条对照证据再判断，别只看颜色。")
        }
        lines.append("出现某个 API 不等于恶意：银行 App 也用钥匙串，输入法也读剪贴板。要看的是「它同时具备哪些能力」。")
        lines.append("越狱插件依赖 CydiaSubstrate / ElleKit 是正常加载方式；真正要警惕的是它同时读敏感数据、带硬编码地址、或者代码段熵很高。")
        if endpoints.contains(where: { $0.kind == .ip }) {
            lines.append("硬编码 IP 是这份报告里最值得核对的一条：正规库会把地址放进配置或域名，写死 IP 多半是为了绕开封锁。")
        }
        lines.append("判断来源比判断代码更有效：从官方源（Havoc、Chariz、作者仓库）拿的包，比群里转发的安全得多。")
        return lines
    }

    // MARK: 工具

    private static func cString(_ bytes: [UInt8], at start: Int, max maxLength: Int) -> String {
        guard start >= 0, start < bytes.count else { return "" }
        var end = start
        let limit = min(bytes.count, start + max(1, maxLength))
        while end < limit, bytes[end] != 0 { end += 1 }
        guard end > start else { return "" }
        return String(bytes: bytes[start..<end], encoding: .utf8) ?? ""
    }

    private static func trimmed(_ text: String) -> String {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.count <= 120 { return value }
        return String(value.prefix(120)) + "…"
    }

    // MARK: 报告

    static func markdown(_ analysis: DylibAnalysis) -> String {
        var lines: [String] = []
        lines.append("# DYLIB 检测 · \(analysis.fileName)")
        lines.append("")
        lines.append("- 文件：`\(analysis.fileName)`（\(Humanize.byteString(UInt64(analysis.fileSize)))）")
        lines.append("- SHA-256：`\(analysis.sha256)`")
        lines.append("- 架构：\(analysis.archList)\(analysis.isFat ? "（胖二进制）" : "")")
        if let primary = analysis.primarySlice {
            lines.append("- 类型：\(primary.fileType) · \(primary.platformLine)")
            if let install = primary.installName {
                lines.append("- 自身 ID：`\(install)`")
            }
            if !primary.uuid.isEmpty {
                lines.append("- UUID：`\(primary.uuid)`")
            }
        }
        lines.append("- 总评：\(analysis.overall.title) · \(analysis.overall.plainTitle)")
        lines.append("- 摘要：\(analysis.summaryText)")
        lines.append("")
        lines.append("## 白话结论")
        lines.append(analysis.verdict)
        lines.append("")
        if let warning = analysis.combinationWarning {
            lines.append("> \(warning)")
            lines.append("")
        }
        lines.append("## 风险分项")
        lines.append("")
        for dimension in analysis.risk {
            lines.append("### \(dimension.name)（\(dimension.level.title) · 置信度 \(dimension.confidence)%）")
            lines.append(dimension.summary)
            for point in dimension.points {
                lines.append("- \(point)")
            }
            lines.append("")
        }
        lines.append("## 依赖清单（\(analysis.dependencies.count) 个）")
        lines.append("")
        if analysis.dependencies.isEmpty {
            lines.append("- 没有 LC_LOAD_DYLIB 之类的依赖记录。")
        } else {
            for dep in analysis.dependencies {
                lines.append("- `\(dep.command)` `\(dep.path)`：\(dep.category.title) · 当前版本 \(dep.currentVersion) · 兼容版本 \(dep.compatibilityVersion)")
            }
        }
        lines.append("")
        lines.append("## Hook 与注入特征（\(analysis.hooks.count) 处）")
        lines.append("")
        if analysis.hooks.isEmpty {
            lines.append("- 没有发现 Hook 框架或反调试的符号 / 字符串。")
        } else {
            for hook in analysis.hooks {
                lines.append("- **\(hook.name)**（\(hook.family)，\(hook.level.plainTitle)）：\(hook.plain)")
                lines.append("  - 证据：\(hook.evidence)")
            }
        }
        lines.append("")
        lines.append("## 敏感行为（\(analysis.privacy.count) 类）")
        lines.append("")
        if analysis.privacy.isEmpty {
            lines.append("- 没有命中钥匙串、剪贴板、通讯录、相册、定位、相机、麦克风等敏感 API。")
        } else {
            for item in analysis.privacy {
                lines.append("- **\(item.area)**（\(item.level.plainTitle)）：\(item.title) · 命中 \(item.apis.joined(separator: "、"))")
                lines.append("  - \(item.plain)")
            }
        }
        lines.append("")
        lines.append("## 外联字符串（\(analysis.endpoints.count) 条）")
        lines.append("")
        if analysis.endpoints.isEmpty {
            lines.append("- 没有网址、域名或 IP。")
        } else {
            for endpoint in analysis.endpoints {
                lines.append("- [\(endpoint.kind.rawValue)] `\(endpoint.value)`（\(endpoint.level.plainTitle)）：\(endpoint.note)")
            }
        }
        lines.append("")
        lines.append("## 切片与结构")
        lines.append("")
        for slice in analysis.slices {
            lines.append("### \(slice.arch) · \(slice.fileType)")
            lines.append("- 平台 / 最低系统：\(slice.platformLine)")
            if let sdk = slice.sdkVersion {
                lines.append("- SDK：\(sdk)")
            }
            lines.append("- 位数：\(slice.is64Bit ? "64 位" : "32 位") · 大小：\(Humanize.byteString(UInt64(slice.sizeBytes)))")
            lines.append("- 符号：\(slice.symbolLine) · Swift 符号 \(slice.swiftSymbolCount) · ObjC 类 \(slice.objcClassCount)")
            lines.append("- 签名块：\(slice.hasCodeSignature ? "有" : "没有") · 加密头：\(slice.cryptid == 0 ? "无" : "有（cryptid \(slice.cryptid)）")")
            if let install = slice.installName {
                lines.append("- 自身 ID：`\(install)`")
            }
            if !slice.rpaths.isEmpty {
                lines.append("- 搜索路径：\(slice.rpaths.map { "`\($0)`" }.joined(separator: "、"))")
            }
            lines.append("- \(slice.note)")
            if !slice.sections.isEmpty {
                lines.append("")
                lines.append("| 区段 | 大小 | 偏移 | 熵 |")
                lines.append("| --- | --- | --- | --- |")
                for section in slice.sections.prefix(24) {
                    lines.append("| \(section.title) | \(Humanize.byteString(section.size)) | \(Humanize.hex(section.offset)) | \(String(format: "%.2f", section.entropy)) |")
                }
            }
            lines.append("")
        }
        lines.append("## 怎么看这份报告")
        lines.append("")
        for item in analysis.advice {
            lines.append("- \(item)")
        }
        lines.append("")
        lines.append("---")
        lines.append("由 墨匠 InkDev 在本机解析生成：没有上传，没有联网，结论只依据这个文件本身。")
        return lines.joined(separator: "\n")
    }
}
