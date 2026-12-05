import Foundation

// MARK: - dSYM 模型

struct DSYMSymbol {
    let name: String
    let address: UInt64
    let size: UInt64
}

struct DSYMImage: Identifiable {
    let id = UUID()
    let name: String
    let uuid: String
    let arch: String
    let symbolCount: Int
    let symbols: [DSYMSymbol]
}

struct DSYMStore {
    let fileName: String
    let images: [DSYMImage]
    let notes: [String]

    var totalSymbols: Int { images.reduce(0) { $0 + $1.symbolCount } }

    func image(uuid: String) -> DSYMImage? {
        let target = uuid.replacingOccurrences(of: "-", with: "").uppercased()
        guard !target.isEmpty else { return nil }
        return images.first { $0.uuid.replacingOccurrences(of: "-", with: "").uppercased() == target }
    }

    func image(name: String) -> DSYMImage? {
        return images.first { $0.name == name }
    }
}

// MARK: - 符号化结果

struct SymbolicatedFrame: Identifiable {
    let id = UUID()
    let index: Int
    let imageName: String
    let address: String
    let originalSymbol: String
    let resolvedSymbol: String?
    let offsetText: String
    let matchedByUUID: Bool
    let note: String
}

struct SymbolicatedThread: Identifiable {
    let id = UUID()
    let index: Int
    let isTriggered: Bool
    let frames: [SymbolicatedFrame]
}

struct SymbolicatedCrash {
    let report: CrashReport
    let store: DSYMStore
    let threads: [SymbolicatedThread]
    let resolvedCount: Int
    let unresolvedCount: Int
    let uuidWarnings: [String]

    var markdown: String {
        var lines: [String] = []
        lines.append("# 崩溃诊断报告 · \(report.appName)")
        lines.append("")
        lines.append("- 文件：\(report.fileName)（\(report.format)）")
        lines.append("- 版本：\(report.appVersion) (\(report.buildVersion))")
        lines.append("- 系统：\(report.osVersion) · 机型 \(report.deviceModel)")
        lines.append("- 时间：\(report.capturedAt)")
        lines.append("- 异常：\(report.exceptionType) \(report.exceptionSubtype)")
        lines.append("- 信号：\(report.signal) · 终止：\(report.termination)")
        lines.append("- dSYM：\(store.fileName)（\(store.images.count) 个镜像 / \(store.totalSymbols) 个符号）")
        lines.append("- 符号化：\(resolvedCount) 帧成功 / \(unresolvedCount) 帧未命中")
        if !uuidWarnings.isEmpty {
            lines.append("")
            lines.append("## 符号化警告")
            for warning in uuidWarnings { lines.append("- " + warning) }
        }
        lines.append("")
        lines.append("## 人话判读")
        for item in report.diagnosis { lines.append("- " + item) }
        lines.append("")
        if let thread = threads.first(where: { $0.isTriggered }) ?? threads.first {
            lines.append("## 崩溃线程 \(thread.index) 调用栈")
            for frame in thread.frames.prefix(40) {
                let symbol = frame.resolvedSymbol ?? frame.originalSymbol
                lines.append("\(frame.index). \(frame.imageName) · \(symbol) \(frame.offsetText)")
            }
        }
        lines.append("")
        lines.append("## 分类")
        lines.append(CrashTaxonomy.category(for: report).title + " —— " + CrashTaxonomy.category(for: report).advice)
        return lines.joined(separator: "\n")
    }
}

// MARK: - 崩溃分类

struct CrashCategoryInfo {
    let key: String
    let title: String
    let advice: String
    let severity: Int
}

enum CrashTaxonomy {
    static func category(for report: CrashReport) -> CrashCategoryInfo {
        let text = (report.exceptionType + " " + report.exceptionSubtype + " " +
                    report.termination + " " + report.signal).uppercased()
        if text.contains("BAD_ACCESS") || text.contains("SIGSEGV") || text.contains("KERN_INVALID_ADDRESS") {
            return CrashCategoryInfo(key: "memory", title: "内存访问（野指针 / 越界）",
                                     advice: "优先检查已释放对象、数组下标与强制解包。", severity: 3)
        }
        if text.contains("0X8BADF00D") || text.contains("WATCHDOG") {
            return CrashCategoryInfo(key: "watchdog", title: "看门狗超时",
                                     advice: "主线程启动或响应超时；把同步 I/O 与重计算移出主线程。", severity: 3)
        }
        if text.contains("JETSAM") || text.contains("MEMORYSTATUS") {
            return CrashCategoryInfo(key: "jetsam", title: "内存被系统回收",
                                     advice: "降低峰值内存：图片降采样、及时释放缓存，用探针测真实上限。", severity: 3)
        }
        if text.contains("SIGABRT") || text.contains("UNCAUGHT") || text.contains("NSINTERNALINCONSISTENCY") {
            return CrashCategoryInfo(key: "abort", title: "主动中止（异常 / 断言）",
                                     advice: "查找未捕获异常、fatalError 与断言失败原因。", severity: 3)
        }
        if text.contains("EXC_BREAKPOINT") || text.contains("SIGTRAP") {
            return CrashCategoryInfo(key: "trap", title: "运行时检查失败",
                                     advice: "Swift 数组越界 / 强解包 nil / 溢出；看最上面一帧。", severity: 2)
        }
        if text.contains("0XDEAD10CC") {
            return CrashCategoryInfo(key: "background", title: "后台资源占用",
                                     advice: "进入后台前结束文件访问与数据库事务。", severity: 2)
        }
        if text.contains("0XC00010FF") || text.contains("THERMAL") {
            return CrashCategoryInfo(key: "thermal", title: "过热保护",
                                     advice: "系统因温度终止进程，降温后复测。", severity: 1)
        }
        if text.contains("DYLD") || text.contains("LIBRARY NOT LOADED") {
            return CrashCategoryInfo(key: "dyld", title: "启动期动态库失败",
                                     advice: "自签时把内嵌 Framework 一起重签，核对 @rpath 与架构。", severity: 3)
        }
        if text.contains("SIGKILL") || text.contains("TERMINATION") {
            return CrashCategoryInfo(key: "terminated", title: "被系统终止",
                                     advice: "查看 Termination Reason 与前台 / 后台状态。", severity: 2)
        }
        return CrashCategoryInfo(key: "other", title: "其他 / 未分类",
                                 advice: "先看崩溃线程前三帧属于哪个模块。", severity: 1)
    }
}

// MARK: - 符号化引擎

enum CrashSymbolicator {

    // MARK: 加载 dSYM

    static func load(url: URL) -> (store: DSYMStore?, error: String?) {
        guard let data = FileStore.data(url) else {
            return (nil, "读不到文件。若 dSYM 在 iCloud 里，先在「文件」App 打开一次。")
        }
        var notes: [String] = []
        var images: [DSYMImage] = []

        // 情况一：zip 包（Xcode Organizer 导出的 .dSYM.zip，或自己压缩的 .dSYM 目录）
        if data.looksLikeZip, let archive = ZipArchive(data: data) {
            var candidates: [ZipEntry] = []
            for entry in archive.entries where !entry.isDirectory {
                let lower = entry.name.lowercased()
                if lower.contains("/dwarf/") || lower.hasSuffix(".dwarf") {
                    candidates.append(entry)
                }
            }
            if candidates.isEmpty {
                // 有些压缩包把 DWARF 文件直接放在根目录
                for entry in archive.entries where !entry.isDirectory {
                    if entry.name.contains(".dsym") && !entry.name.hasSuffix(".plist") {
                        candidates.append(entry)
                    }
                }
            }
            for entry in candidates.prefix(12) {
                guard let binary = archive.extract(entry) else { continue }
                if let image = parseImage(data: binary, name: entry.name) {
                    images.append(image)
                }
            }
            if images.isEmpty {
                notes.append("压缩包里没有找到 DWARF 文件（通常路径是 xxx.dSYM/Contents/Resources/DWARF/xxx）。")
            }
        } else if let image = parseImage(data: data, name: url.lastPathComponent) {
            images.append(image)
        } else {
            return (nil, "这不是可解析的 dSYM：既不是压缩包，也不像 Mach-O。请选择 .dSYM.zip 或 dSYM 内的 DWARF 文件。")
        }

        if images.isEmpty {
            return (nil, notes.first ?? "没有解析出任何镜像。")
        }
        notes.append("符号化只使用地址最接近的函数符号，不含行号（行号需要完整 DWARF 调试信息，本 App 不解析）。")
        return (DSYMStore(fileName: url.lastPathComponent, images: images, notes: notes), nil)
    }

    /// 解析一个 Mach-O（dSYM 里的 DWARF 文件），取出 UUID、架构与符号表
    static func parseImage(data: Data, name: String) -> DSYMImage? {
        let bytes = [UInt8](data)
        guard bytes.count >= 32 else { return nil }
        var reader = ByteReader(bytes)
        guard let magic = reader.u32le() else { return nil }
        if magic == 0xBEBAFECA || magic == 0xBFBAFECA { return nil }
        let is64: Bool
        let littleEndian: Bool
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
        _ = read32(&reader)
        let ncmds = read32(&reader)
        _ = read32(&reader)
        _ = read32(&reader)
        if is64 { _ = read32(&reader) }

        var cursor = is64 ? 32 : 28
        var uuid = ""
        var symoff: UInt32 = 0
        var nsyms: UInt32 = 0
        var stroff: UInt32 = 0
        var strsize: UInt32 = 0
        var hasSymtab = false
        for _ in 0..<Int(min(ncmds, UInt32(4096))) {
            guard cursor + 8 <= bytes.count else { break }
            var r = ByteReader(bytes); r.seek(cursor)
            let cmd = read32(&r)
            let size = read32(&r)
            guard size >= 8, cursor + Int(size) <= bytes.count else { break }
            if cmd == 0x1B, size >= 24 {
                uuid = UUIDTools.format(Array(bytes[(cursor + 8)..<(cursor + 24)]))
            } else if cmd == 0x2, size >= 24 {
                var s = ByteReader(bytes); s.seek(cursor + 8)
                symoff = read32(&s)
                nsyms = read32(&s)
                stroff = read32(&s)
                strsize = read32(&s)
                hasSymtab = true
            }
            cursor += Int(size)
        }
        guard hasSymtab, nsyms > 0 else { return nil }
        let entrySize = is64 ? 16 : 12
        var raw: [DSYMSymbol] = []
        raw.reserveCapacity(min(Int(nsyms), 200_000))
        var r2 = ByteReader(bytes)
        let maxCount = min(Int(nsyms), 200_000)
        for index in 0..<maxCount {
            let start = Int(symoff) + index * entrySize
            guard start + entrySize <= bytes.count else { break }
            r2.seek(start)
            let strx = read32(&r2)
            let typeRaw = r2.u8() ?? 0
            _ = r2.u8()
            _ = r2.u16le()
            let value = is64 ? read64(&r2) : UInt64(read32(&r2))
            if (typeRaw & 0xE0) != 0 { continue }
            if (typeRaw & 0x0E) != 0x0E { continue }
            let nameStart = Int(stroff) + Int(strx)
            guard nameStart > 0, nameStart < bytes.count else { continue }
            var end = nameStart
            let limit = min(bytes.count, Int(stroff) + Int(strsize))
            while end < limit, bytes[end] != 0 { end += 1 }
            guard end > nameStart else { continue }
            let symbolName = String(bytes: bytes[nameStart..<end], encoding: .utf8) ?? ""
            if symbolName.isEmpty { continue }
            raw.append(DSYMSymbol(name: symbolName, address: value, size: 0))
        }
        guard !raw.isEmpty else { return nil }
        raw.sort { $0.address < $1.address }
        var symbols: [DSYMSymbol] = []
        symbols.reserveCapacity(raw.count)
        for index in 0..<raw.count {
            let current = raw[index]
            let next = index + 1 < raw.count ? raw[index + 1].address : current.address + 1
            let size = next > current.address ? next - current.address : 0
            symbols.append(DSYMSymbol(name: current.name, address: current.address, size: size))
        }
        return DSYMImage(name: name.components(separatedBy: "/").last ?? name,
                         uuid: uuid,
                         arch: MachOParser.archName(cpuType: cpuType, cpuSubtype: cpuSubtype),
                         symbolCount: symbols.count,
                         symbols: symbols)
    }

    // MARK: 符号化

    static func symbolicate(report: CrashReport, store: DSYMStore) -> SymbolicatedCrash {
        var warnings: [String] = []
        var uuidCache: [String: Bool] = [:]
        var resolvedTotal = 0
        var unresolvedTotal = 0

        var threads: [SymbolicatedThread] = []
        for thread in report.threads {
            var frames: [SymbolicatedFrame] = []
            for frame in thread.frames {
                let image = report.images.first { $0.name == frame.imageName }
                var resolved: String? = nil
                var offsetText = ""
                var matched = false
                var note = ""
                if let image = image, let address = absoluteAddress(frame: frame, image: image) {
                    let uuidMatch = checkUUID(image: image, store: store, cache: &uuidCache)
                    matched = uuidMatch
                    if !uuidMatch && !image.uuid.isEmpty && !store.images.isEmpty {
                        note = "UUID 不匹配：这个 dSYM 不是这次构建的"
                    }
                    let fallbackImage: DSYMImage? = store.images.count == 1 ? store.images[0] : nil
                    let storeImage = store.image(uuid: image.uuid) ?? fallbackImage
                    if let storeImage = storeImage, let symbol = lookup(address: address, in: storeImage) {
                        resolved = symbol.0
                        offsetText = String(format: "+%llu", symbol.1)
                        if !uuidMatch {
                            note = store.images.count == 1
                                ? "dSYM 只有一个镜像，UUID 对不上时符号可能错位"
                                : note
                        }
                    } else if note.isEmpty {
                        note = "地址不在任何符号范围内"
                    }
                } else {
                    note = "这个镜像没有 UUID / 基址信息"
                }

                if resolved == nil {
                    // 系统库或没带 dSYM 的镜像：保留原始符号
                    if frame.symbol.contains("0x") || frame.symbol.hasPrefix("（") {
                        unresolvedTotal += 1
                    }
                } else {
                    resolvedTotal += 1
                }
                frames.append(SymbolicatedFrame(index: frame.index,
                                                imageName: frame.imageName,
                                                address: frame.offset,
                                                originalSymbol: frame.symbol,
                                                resolvedSymbol: resolved,
                                                offsetText: offsetText.isEmpty ? (frame.file.isEmpty ? "" : frame.file) : offsetText,
                                                matchedByUUID: matched,
                                                note: note))
            }
            threads.append(SymbolicatedThread(index: thread.index,
                                              isTriggered: thread.isTriggered,
                                              frames: frames))
        }

        for image in report.images {
            if image.uuid.isEmpty { continue }
            if store.image(uuid: image.uuid) == nil && store.images.count > 1 {
                warnings.append("崩溃里的镜像 \(image.name)（\(image.uuid)）在 dSYM 中没有对应 UUID。")
            }
        }
        if store.images.count == 1,
           let crashImage = report.images.first(where: { $0.name.contains(".app/") || $0.name == report.appName }),
           !crashImage.uuid.isEmpty,
           store.images[0].uuid != crashImage.uuid {
            warnings.append("dSYM 的 UUID 与崩溃日志里的主 App 不一致：符号地址可能整体偏移，结论不可信。请用同一构建（同一次 Archive）导出的 dSYM。")
        }

        return SymbolicatedCrash(report: report,
                                 store: store,
                                 threads: threads,
                                 resolvedCount: resolvedTotal,
                                 unresolvedCount: unresolvedTotal,
                                 uuidWarnings: warnings)
    }

    static func absoluteAddress(frame: CrashFrame, image: CrashImage) -> UInt64? {
        let base = parseHex(image.base)
        let offset = parseHex(frame.offset)
        if let base = base, let offset = offset {
            if offset >= base { return offset }
            return base + offset
        }
        // 老式日志：offset 字段本身就是绝对地址
        return offset ?? base
    }

    static func lookup(address: UInt64, in image: DSYMImage) -> (String, UInt64)? {
        guard !image.symbols.isEmpty else { return nil }
        var low = 0
        var high = image.symbols.count - 1
        var best: DSYMSymbol? = nil
        while low <= high {
            let mid = (low + high) / 2
            let symbol = image.symbols[mid]
            if symbol.address <= address {
                best = symbol
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        guard let symbol = best else { return nil }
        return (symbol.name, address - symbol.address)
    }

    private static func checkUUID(image: CrashImage, store: DSYMStore, cache: inout [String: Bool]) -> Bool {
        if let cached = cache[image.uuid] { return cached }
        let matched = store.image(uuid: image.uuid) != nil
        cache[image.uuid] = matched
        return matched
    }

    private static func parseHex(_ text: String) -> UInt64? {
        var value = text.trimmingCharacters(in: .whitespaces)
        if value.hasPrefix("0x") || value.hasPrefix("0X") { value = String(value.dropFirst(2)) }
        guard !value.isEmpty, value.count <= 16 else { return nil }
        return UInt64(value, radix: 16)
    }
}
