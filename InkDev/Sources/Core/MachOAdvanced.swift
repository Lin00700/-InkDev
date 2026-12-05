import Foundation

// MARK: - 数据模型

struct MachOLoadCommand: Identifiable {
    let id = UUID()
    let index: Int
    let cmd: UInt32
    let name: String
    let size: Int
    let summary: String
    let fields: [(String, String)]
}

enum MachOSymbolKind: String {
    case imported = "导入（未定义）"
    case exported = "导出（已定义）"
    case local = "本地符号"
    case debug = "调试符号"
}

struct MachOSymbol: Identifiable {
    let id = UUID()
    let name: String
    let kind: MachOSymbolKind
    let typeRaw: UInt8
    let sectionIndex: UInt8
    let value: UInt64
    let isSwift: Bool
    let isCPlusPlus: Bool
    let hint: String
}

struct MachOSectionStat: Identifiable {
    let id = UUID()
    let segment: String
    let section: String
    let size: UInt64
    let offset: UInt64
    let align: UInt32
    let flags: UInt32
}

struct MachOInstructionMix {
    let sampledCount: Int
    let totalTextBytes: UInt64
    let branches: Int          // B / Bcc
    let calls: Int             // BL
    let returns: Int           // RET
    let loadsStores: Int
    let moves: Int
    let arithmetic: Int
    let compares: Int
    let addressOps: Int        // ADRP / ADD page
    let other: Int

    var summaryLines: [(String, Int)] {
        return [("调用 BL", calls),
                ("跳转 B", branches),
                ("返回 RET", returns),
                ("访存 LDR/STR", loadsStores),
                ("搬移 MOV", moves),
                ("算术 ADD/SUB", arithmetic),
                ("比较 CMP", compares),
                ("取址 ADRP", addressOps),
                ("其他", other)]
    }
}

struct AdvancedMachO {
    let fileName: String
    let fileSize: Int
    let archName: String
    let fileTypeName: String
    let isFat: Bool
    let commands: [MachOLoadCommand]
    let sections: [MachOSectionStat]
    let symbolTableAvailable: Bool
    let symbolCount: Int
    let undefinedCount: Int
    let definedCount: Int
    let symbols: [MachOSymbol]
    let truncatedSymbols: Bool
    let instructionMix: MachOInstructionMix?
    let headerNote: String
}

// MARK: - 依赖树

struct MachODependencyNode: Identifiable {
    let id = UUID()
    let name: String
    let path: String
    let origin: String       // 系统 / 包内 / 缺失
    let children: [MachODependencyNode]
}

// MARK: - 解析器

enum MachOAdvanced {

    // MARK: 主入口

    static func analyze(data: Data, fileName: String) -> AdvancedMachO? {
        let bytes = [UInt8](data)
        guard bytes.count >= 28 else { return nil }
        var reader = ByteReader(bytes)
        guard let magic = reader.u32le() else { return nil }

        if magic == 0xBEBAFECA || magic == 0xBFBAFECA {
            // 胖二进制：取第一个 arm64 切片
            guard let slices = fatSlices(bytes: bytes, is64: magic == 0xBFBAFECA), !slices.isEmpty else { return nil }
            let chosen = slices.first(where: { $0.arch == "arm64" || $0.arch == "arm64e" }) ?? slices[0]
            let sliceData = Data(bytes[chosen.offset..<(chosen.offset + chosen.size)])
            guard var result = analyze(data: sliceData, fileName: fileName) else { return nil }
            result = AdvancedMachO(fileName: result.fileName,
                                   fileSize: bytes.count,
                                   archName: result.archName + "（胖二进制切片）",
                                   fileTypeName: result.fileTypeName,
                                   isFat: true,
                                   commands: result.commands,
                                   sections: result.sections,
                                   symbolTableAvailable: result.symbolTableAvailable,
                                   symbolCount: result.symbolCount,
                                   undefinedCount: result.undefinedCount,
                                   definedCount: result.definedCount,
                                   symbols: result.symbols,
                                   truncatedSymbols: result.truncatedSymbols,
                                   instructionMix: result.instructionMix,
                                   headerNote: result.headerNote)
            return result
        }

        var is64 = false
        var littleEndian = true
        switch magic {
        case 0xFEEDFACF: is64 = true; littleEndian = true
        case 0xFEEDFACE: is64 = false; littleEndian = true
        case 0xCFFAEDFE: is64 = true; littleEndian = false
        case 0xCEFAEDFE: is64 = false; littleEndian = false
        default: return nil
        }

        reader.seek(4)
        func read32(_ r: inout ByteReader) -> UInt32 {
            return littleEndian ? (r.u32le() ?? 0) : (r.u32be() ?? 0)
        }
        func read64(_ r: inout ByteReader) -> UInt64 {
            return littleEndian ? (r.u64le() ?? 0) : (r.u64be() ?? 0)
        }

        let cpuType = Int32(bitPattern: read32(&reader))
        let cpuSubtype = Int32(bitPattern: read32(&reader))
        let fileType = read32(&reader)
        let ncmds = read32(&reader)
        let sizeofcmds = read32(&reader)
        _ = read32(&reader) // flags
        if is64 { _ = read32(&reader) }

        let headerSize = is64 ? 32 : 28
        var cursor = headerSize
        var commands: [MachOLoadCommand] = []
        var sections: [MachOSectionStat] = []
        var symtabOffset: UInt32? = nil
        var symtabCount: UInt32 = 0
        var stringOffset: UInt32? = nil
        var stringSize: UInt32 = 0
        var textOffset: UInt64? = nil
        var textSize: UInt64 = 0

        for index in 0..<Int(min(ncmds, UInt32(4096))) {
            guard cursor + 8 <= bytes.count else { break }
            var commandReader = ByteReader(bytes)
            commandReader.seek(cursor)
            let cmd = read32(&commandReader)
            let cmdSize = read32(&commandReader)
            guard cmdSize >= 8, cursor + Int(cmdSize) <= bytes.count else { break }

            var fields: [(String, String)] = []
            switch cmd {
            case 0x2: // LC_SYMTAB
                var r = ByteReader(bytes); r.seek(cursor + 8)
                let symoff = read32(&r)
                let nsyms = read32(&r)
                let stroff = read32(&r)
                let strsize = read32(&r)
                symtabOffset = symoff
                symtabCount = nsyms
                stringOffset = stroff
                stringSize = strsize
                fields = [("符号表偏移", Humanize.hex(UInt64(symoff))),
                          ("符号数", "\(nsyms)"),
                          ("字符串表偏移", Humanize.hex(UInt64(stroff))),
                          ("字符串表大小", Humanize.byteString(UInt64(strsize)))]
            case 0x19: // LC_SEGMENT_64
                let segName = cString(bytes, at: cursor + 8, max: 16)
                var r = ByteReader(bytes); r.seek(cursor + 24)
                let vmaddr = read64(&r)
                let vmsize = read64(&r)
                let fileoff = read64(&r)
                let filesize = read64(&r)
                _ = vmaddr
                fields = [("段名", segName),
                          ("虚拟地址", Humanize.hex(vmaddr)),
                          ("虚拟大小", Humanize.byteString(vmsize)),
                          ("文件偏移", Humanize.hex(fileoff)),
                          ("文件大小", Humanize.byteString(filesize))]
                if cmdSize >= 72 {
                    var nr = ByteReader(bytes); nr.seek(cursor + 64)
                    let nsects = read32(&nr)
                    fields.append(("节数", "\(nsects)"))
                    var sectionCursor = cursor + 72
                    for _ in 0..<Int(min(nsects, 512)) {
                        guard sectionCursor + 80 <= bytes.count else { break }
                        let sectName = cString(bytes, at: sectionCursor, max: 16)
                        let sectSeg = cString(bytes, at: sectionCursor + 16, max: 16)
                        var sr = ByteReader(bytes); sr.seek(sectionCursor + 32)
                        let addr = read64(&sr)
                        let size = read64(&sr)
                        let offset = read32(&sr)
                        let align = read32(&sr)
                        _ = addr
                        let flags = read32(&sr)
                        sections.append(MachOSectionStat(segment: sectSeg,
                                                         section: sectName,
                                                         size: size,
                                                         offset: UInt64(offset),
                                                         align: align,
                                                         flags: flags))
                        if sectName == "__text" && (sectSeg == "__TEXT") {
                            textOffset = UInt64(offset)
                            textSize = size
                        }
                        sectionCursor += 80
                    }
                }
            case 0x1B: // LC_UUID
                if cmdSize >= 24 {
                    let uuid = UUIDTools.format(Array(bytes[(cursor + 8)..<(cursor + 24)]))
                    fields = [("UUID", uuid)]
                }
            case 0x32: // LC_BUILD_VERSION
                if cmdSize >= 24 {
                    var r = ByteReader(bytes); r.seek(cursor + 8)
                    let platform = read32(&r)
                    let minos = read32(&r)
                    let sdk = read32(&r)
                    fields = [("平台", MachOParser.platformName(platform)),
                              ("最低系统", MachOParser.versionString(minos)),
                              ("SDK", MachOParser.versionString(sdk))]
                }
            case 0x25: // LC_VERSION_MIN_IPHONEOS
                if cmdSize >= 16 {
                    var r = ByteReader(bytes); r.seek(cursor + 8)
                    let version = read32(&r)
                    let sdk = read32(&r)
                    fields = [("最低系统", MachOParser.versionString(version)),
                              ("SDK", MachOParser.versionString(sdk))]
                }
            case 0x1D: // LC_CODE_SIGNATURE
                if cmdSize >= 16 {
                    var r = ByteReader(bytes); r.seek(cursor + 8)
                    let offset = read32(&r)
                    let size = read32(&r)
                    fields = [("签名偏移", Humanize.hex(UInt64(offset))),
                              ("签名大小", Humanize.byteString(UInt64(size)))]
                }
            case 0xC, 0xD, 0x80000018, 0x8000001F, 0x80000023:
                if cmdSize >= 24 {
                    var r = ByteReader(bytes); r.seek(cursor + 8)
                    let nameOffset = read32(&r)
                    let timestamp = read32(&r)
                    let current = read32(&r)
                    let compat = read32(&r)
                    _ = timestamp
                    let path = cString(bytes, at: cursor + Int(nameOffset), max: Int(cmdSize))
                    fields = [("路径", path),
                              ("当前版本", MachOParser.versionString(current)),
                              ("兼容版本", MachOParser.versionString(compat))]
                }
            case 0x8000001C: // LC_RPATH
                if cmdSize >= 12 {
                    var r = ByteReader(bytes); r.seek(cursor + 8)
                    let pathOffset = read32(&r)
                    let path = cString(bytes, at: cursor + Int(pathOffset), max: Int(cmdSize))
                    fields = [("搜索路径", path)]
                }
            case 0x26: // LC_FUNCTION_STARTS
                if cmdSize >= 16 {
                    var r = ByteReader(bytes); r.seek(cursor + 8)
                    let offset = read32(&r)
                    let size = read32(&r)
                    fields = [("函数起始表偏移", Humanize.hex(UInt64(offset))),
                              ("大小", Humanize.byteString(UInt64(size)))]
                }
            case 0x80000022: // LC_DYLD_INFO_ONLY
                if cmdSize >= 48 {
                    var r = ByteReader(bytes); r.seek(cursor + 8)
                    let rebaseOff = read32(&r); let rebaseSize = read32(&r)
                    let bindOff = read32(&r); let bindSize = read32(&r)
                    let weakOff = read32(&r); let weakSize = read32(&r)
                    let lazyOff = read32(&r); let lazySize = read32(&r)
                    let exportOff = read32(&r); let exportSize = read32(&r)
                    fields = [("Rebase", Humanize.byteString(UInt64(rebaseSize)) + " @" + Humanize.hex(UInt64(rebaseOff))),
                              ("Bind", Humanize.byteString(UInt64(bindSize)) + " @" + Humanize.hex(UInt64(bindOff))),
                              ("Weak Bind", Humanize.byteString(UInt64(weakSize)) + " @" + Humanize.hex(UInt64(weakOff))),
                              ("Lazy Bind", Humanize.byteString(UInt64(lazySize)) + " @" + Humanize.hex(UInt64(lazyOff))),
                              ("导出 Trie", Humanize.byteString(UInt64(exportSize)) + " @" + Humanize.hex(UInt64(exportOff)))]
                }
            case 0x80000034: // LC_DYLD_CHAINED_FIXUPS
                if cmdSize >= 16 {
                    var r = ByteReader(bytes); r.seek(cursor + 8)
                    let offset = read32(&r); let size = read32(&r)
                    fields = [("链式修复偏移", Humanize.hex(UInt64(offset))),
                              ("大小", Humanize.byteString(UInt64(size)))]
                }
            default:
                fields = [("说明", "未特别展开的加载命令")]
            }

            let name = commandName(cmd)
            let summary = fields.first.map { "\($0.0)：\($0.1)" } ?? "—"
            commands.append(MachOLoadCommand(index: index,
                                             cmd: cmd,
                                             name: name,
                                             size: Int(cmdSize),
                                             summary: summary,
                                             fields: fields))
            cursor += Int(cmdSize)
        }

        // 符号表
        var symbols: [MachOSymbol] = []
        var symbolCount = 0
        var undefinedCount = 0
        var definedCount = 0
        var truncated = false
        var symbolAvailable = false
        if let symoff = symtabOffset, let stroff = stringOffset, symtabCount > 0 {
            symbolAvailable = true
            symbolCount = Int(symtabCount)
            let entrySize = is64 ? 16 : 12
            let maxCount = min(Int(symtabCount), 60_000)
            var r = ByteReader(bytes)
            var localUndefined = 0
            var localDefined = 0
            for index in 0..<maxCount {
                let entryStart = Int(symoff) + index * entrySize
                guard entryStart + entrySize <= bytes.count else { break }
                r.seek(entryStart)
                let strx = read32(&r)
                let typeRaw = r.u8() ?? 0
                let sect = r.u8() ?? 0
                _ = r.u16le()
                let value = is64 ? read64(&r) : UInt64(read32(&r))
                let nameStart = Int(stroff) + Int(strx)
                guard nameStart < bytes.count else { continue }
                let name = cString(bytes, at: nameStart, max: Int(stringSize) > 0 ? min(Int(stringSize), 4096) : 4096)
                guard !name.isEmpty else { continue }
                let kind = classify(typeRaw: typeRaw)
                if kind == .imported { localUndefined += 1 }
                if kind == .exported { localDefined += 1 }
                let info = symbolHint(name)
                if symbols.count < 12_000 {
                    symbols.append(MachOSymbol(name: name,
                                               kind: kind,
                                               typeRaw: typeRaw,
                                               sectionIndex: sect,
                                               value: value,
                                               isSwift: info.swift,
                                               isCPlusPlus: info.cxx,
                                               hint: info.hint))
                } else {
                    truncated = true
                }
            }
            undefinedCount = localUndefined
            definedCount = localDefined
        }

        // 指令统计
        var mix: MachOInstructionMix? = nil
        if let offset = textOffset, textSize > 0, UInt64(offset) + 4 <= UInt64(bytes.count) {
            mix = instructionMix(bytes: bytes, offset: Int(offset), size: Int(min(textSize, UInt64(bytes.count - Int(offset)))))
        }

        return AdvancedMachO(fileName: fileName,
                             fileSize: bytes.count,
                             archName: MachOParser.archName(cpuType: cpuType, cpuSubtype: cpuSubtype),
                             fileTypeName: MachOParser.fileTypeName(fileType),
                             isFat: false,
                             commands: commands,
                             sections: sections,
                             symbolTableAvailable: symbolAvailable,
                             symbolCount: symbolCount,
                             undefinedCount: undefinedCount,
                             definedCount: definedCount,
                             symbols: symbols,
                             truncatedSymbols: truncated,
                             instructionMix: mix,
                             headerNote: "加载命令 \(ncmds) 条 / \(Humanize.byteString(UInt64(sizeofcmds)))")
    }

    // MARK: 指令统计

    private static func instructionMix(bytes: [UInt8], offset: Int, size: Int) -> MachOInstructionMix {
        var calls = 0, branches = 0, returns = 0, loads = 0, moves = 0
        var arithmetic = 0, compares = 0, addressOps = 0, other = 0
        let stride = 4
        let maxSamples = 40_000
        var sampled = 0
        var cursor = offset
        let end = min(bytes.count, offset + size)
        while cursor + 4 <= end && sampled < maxSamples {
            let word = UInt32(bytes[cursor])
                | (UInt32(bytes[cursor + 1]) << 8)
                | (UInt32(bytes[cursor + 2]) << 16)
                | (UInt32(bytes[cursor + 3]) << 24)
            if word == 0xD503201F { // NOP
                other += 1
            } else if word == 0xD65F03C0 || (word & 0xFFFFFC1F) == 0xD65F0000 {
                returns += 1
            } else if (word & 0xFC000000) == 0x94000000 {
                calls += 1
            } else if (word & 0x7C000000) == 0x14000000 {
                branches += 1
            } else if (word & 0xFFFFFC1F) == 0xD61F0000 || (word & 0xFFFFFC1F) == 0xD63F0000 {
                branches += 1
            } else if (word & 0x3B000000) == 0x39000000 || (word & 0x3B000000) == 0x3D000000
                        || (word & 0x3F000000) == 0x3C000000 || (word & 0x3F000000) == 0x3D000000 {
                loads += 1
            } else if (word & 0x7F800000) == 0x52800000 || (word & 0x7F800000) == 0x72800000
                        || (word & 0x7F200000) == 0x2A000000 || (word & 0x7F200000) == 0x32000000 {
                moves += 1
            } else if (word & 0x1F000000) == 0x11000000 || (word & 0x1F000000) == 0x0B000000 {
                arithmetic += 1
            } else if (word & 0x7F400000) == 0x6B000000 || (word & 0x7F400000) == 0x71000000 {
                compares += 1
            } else if (word & 0x9F000000) == 0x90000000 {
                addressOps += 1
            } else {
                other += 1
            }
            sampled += 1
            cursor += stride
        }
        return MachOInstructionMix(sampledCount: sampled,
                                   totalTextBytes: UInt64(size),
                                   branches: branches,
                                   calls: calls,
                                   returns: returns,
                                   loadsStores: loads,
                                   moves: moves,
                                   arithmetic: arithmetic,
                                   compares: compares,
                                   addressOps: addressOps,
                                   other: other)
    }

    // MARK: 符号分类

    static func classify(typeRaw: UInt8) -> MachOSymbolKind {
        if (typeRaw & 0xE0) != 0 { return .debug }
        let basic = typeRaw & 0x0E
        let external = (typeRaw & 0x01) != 0
        if basic == 0x00 {
            return external ? .imported : .local
        }
        if basic == 0x0E {
            return external ? .exported : .local
        }
        return external ? .exported : .local
    }

    /// Swift / C++ 符号的可读提示（不做完整 demangle，但告诉用户这是什么、怎么还原）
    static func symbolHint(_ name: String) -> (swift: Bool, cxx: Bool, hint: String) {
        if name.hasPrefix("_$s") || name.hasPrefix("$s") {
            return (true, false, "Swift 符号（编码名，可用 swift-demangle 还原）")
        }
        if name.hasPrefix("_$S") || name.hasPrefix("$S") {
            return (true, false, "Swift 符号（旧版编码，可用 swift-demangle 还原）")
        }
        if name.hasPrefix("__ZN") || name.hasPrefix("_ZN") || name.contains("__Z") {
            return (false, true, "C++ 符号（Itanium 编码，可用 c++filt 还原）")
        }
        if name.hasPrefix("_OBJC_CLASS_$_") {
            return (false, false, "Objective-C 类：" + name.replacingOccurrences(of: "_OBJC_CLASS_$_", with: ""))
        }
        if name.hasPrefix("_OBJC_METACLASS_$_") {
            return (false, false, "Objective-C 元类：" + name.replacingOccurrences(of: "_OBJC_METACLASS_$_", with: ""))
        }
        if name.hasPrefix("-[") || name.hasPrefix("+[") {
            return (false, false, "Objective-C 方法")
        }
        if name.hasPrefix("_") && name.count > 1 {
            return (false, false, "C 符号（去掉前导下划线即源码名）")
        }
        return (false, false, "")
    }

    // MARK: 依赖树

    /// 用 IPA 分析结果构建「谁加载谁」的依赖树，并标出包内缺失的 @rpath 依赖。
    static func dependencyForest(analysis: IPAAnalysis) -> [MachODependencyNode] {
        let bundledFrameworks = Set(analysis.frameworkNames.map { $0.lowercased() })
        let bundledDylibs = Set(analysis.binaries.compactMap { binary -> String? in
            let last = binary.path.components(separatedBy: "/").last ?? ""
            return last.hasSuffix(".dylib") ? last.lowercased() : nil
        })
        var nodes: [MachODependencyNode] = []
        for binary in analysis.binaries.prefix(6) {
            guard let machO = binary.machO else { continue }
            var children: [MachODependencyNode] = []
            for dylib in machO.allDylibs where dylib.kind != "自身 ID" {
                let last = dylib.path.components(separatedBy: "/").last ?? dylib.path
                let lower = last.lowercased()
                var origin = "系统"
                if dylib.path.hasPrefix("/System/") || dylib.path.hasPrefix("/usr/lib/") {
                    origin = "系统"
                } else if bundledFrameworks.contains(lower.replacingOccurrences(of: ".framework", with: "")) || bundledDylibs.contains(lower) {
                    origin = "包内"
                } else if dylib.path.contains("@rpath") || dylib.path.contains("@executable_path") {
                    origin = "缺失"
                } else {
                    origin = "外部"
                }
                children.append(MachODependencyNode(name: last, path: dylib.path, origin: origin, children: []))
            }
            children.sort { left, right in
                let order: [String: Int] = ["缺失": 0, "包内": 1, "外部": 2, "系统": 3]
                return (order[left.origin] ?? 9) < (order[right.origin] ?? 9)
            }
            let name = binary.path.components(separatedBy: "/").last ?? binary.path
            nodes.append(MachODependencyNode(name: name, path: binary.path, origin: "起点", children: children))
        }
        return nodes
    }

    // MARK: 加载命令名称

    static func commandName(_ cmd: UInt32) -> String {
        switch cmd {
        case 0x1: return "LC_SEGMENT"
        case 0x2: return "LC_SYMTAB"
        case 0x3: return "LC_SYMSEG"
        case 0x4: return "LC_THREAD"
        case 0x5: return "LC_UNIXTHREAD"
        case 0xB: return "LC_DYSYMTAB"
        case 0xC: return "LC_LOAD_DYLIB"
        case 0xD: return "LC_ID_DYLIB"
        case 0xE: return "LC_LOAD_DYLINKER"
        case 0xF: return "LC_ID_DYLINKER"
        case 0x1B: return "LC_UUID"
        case 0x1C: return "LC_CODE_SIGNATURE"
        case 0x19: return "LC_SEGMENT_64"
        case 0x1D: return "LC_CODE_SIGNATURE"
        case 0x1E: return "LC_SEGMENT_SPLIT_INFO"
        case 0x1F: return "LC_REEXPORT_DYLIB"
        case 0x20: return "LC_LAZY_LOAD_DYLIB"
        case 0x21: return "LC_ENCRYPTION_INFO"
        case 0x22: return "LC_DYLD_INFO"
        case 0x23: return "LC_DYLD_INFO_ONLY"
        case 0x24: return "LC_LOAD_UPWARD_DYLIB"
        case 0x25: return "LC_VERSION_MIN_MACOSX"
        case 0x26: return "LC_FUNCTION_STARTS"
        case 0x27: return "LC_DYLD_ENVIRONMENT"
        case 0x28: return "LC_MAIN"
        case 0x29: return "LC_DATA_IN_CODE"
        case 0x2A: return "LC_SOURCE_VERSION"
        case 0x2B: return "LC_DYLIB_CODE_SIGN_DRS"
        case 0x2C: return "LC_ENCRYPTION_INFO_64"
        case 0x2D: return "LC_LINKER_OPTION"
        case 0x2E: return "LC_LINKER_OPTIMIZATION_HINT"
        case 0x2F: return "LC_VERSION_MIN_TVOS"
        case 0x30: return "LC_VERSION_MIN_WATCHOS"
        case 0x31: return "LC_NOTE"
        case 0x32: return "LC_BUILD_VERSION"
        case 0x80000018: return "LC_LOAD_WEAK_DYLIB"
        case 0x8000001C: return "LC_RPATH"
        case 0x8000001F: return "LC_REEXPORT_DYLIB"
        case 0x80000022: return "LC_DYLD_INFO_ONLY"
        case 0x80000023: return "LC_LOAD_UPWARD_DYLIB"
        case 0x80000028: return "LC_MAIN"
        case 0x80000033: return "LC_DYLD_EXPORTS_TRIE"
        case 0x80000034: return "LC_DYLD_CHAINED_FIXUPS"
        default: return "LC_0x" + String(cmd, radix: 16, uppercase: true)
        }
    }

    // MARK: 工具

    private struct FatSlice {
        let arch: String
        let offset: Int
        let size: Int
    }

    private static func fatSlices(bytes: [UInt8], is64: Bool) -> [FatSlice]? {
        var reader = ByteReader(bytes)
        reader.seek(4)
        guard let count = reader.u32be(), count > 0, count < 32 else { return nil }
        var slices: [FatSlice] = []
        for _ in 0..<Int(count) {
            let cpuType = Int32(bitPattern: reader.u32be() ?? 0)
            let cpuSubtype = Int32(bitPattern: reader.u32be() ?? 0)
            let offset: UInt64
            let size: UInt64
            if is64 {
                guard let o = reader.u64be(), let s = reader.u64be() else { break }
                offset = o; size = s
                _ = reader.u32be()
                _ = reader.u32be()
            } else {
                guard let o = reader.u32be(), let s = reader.u32be() else { break }
                offset = UInt64(o); size = UInt64(s)
                _ = reader.u32be()
            }
            guard offset + size <= UInt64(bytes.count), size > 0 else { continue }
            slices.append(FatSlice(arch: MachOParser.archName(cpuType: cpuType, cpuSubtype: cpuSubtype),
                                   offset: Int(offset),
                                   size: Int(size)))
        }
        return slices
    }

    private static func cString(_ bytes: [UInt8], at start: Int, max maxLength: Int) -> String {
        guard start >= 0, start < bytes.count else { return "" }
        var end = start
        let limit = min(bytes.count, start + max(1, maxLength))
        while end < limit, bytes[end] != 0 { end += 1 }
        return String(bytes: bytes[start..<end], encoding: .utf8) ?? ""
    }
}
