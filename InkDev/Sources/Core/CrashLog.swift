import Foundation

// MARK: - 数据模型

struct CrashFrame: Identifiable {
    let id = UUID()
    let index: Int
    let imageName: String
    let imagePath: String
    let symbol: String
    let file: String
    let line: Int?
    let offset: String
}

struct CrashThread: Identifiable {
    let id = UUID()
    let index: Int
    let name: String
    let queue: String
    let isTriggered: Bool
    let frames: [CrashFrame]
}

struct CrashImage: Identifiable {
    let id = UUID()
    let name: String
    let path: String
    let uuid: String
    let base: String
    let size: String
    let arch: String
}

struct CrashReport {
    let fileName: String
    let fileSize: Int
    let format: String
    let appName: String
    let bundleID: String
    let appVersion: String
    let buildVersion: String
    let osVersion: String
    let deviceModel: String
    let cpuType: String
    let incidentID: String
    let capturedAt: String
    let launchedAt: String
    let uptime: String
    let exceptionType: String
    let exceptionSubtype: String
    let exceptionCodes: String
    let signal: String
    let termination: String
    let faultingThread: Int
    let threads: [CrashThread]
    let images: [CrashImage]
    let diagnosis: [String]
    let rawText: String

    var triggeredThread: CrashThread? {
        if let thread = threads.first(where: { $0.isTriggered }) { return thread }
        if faultingThread >= 0, faultingThread < threads.count { return threads[faultingThread] }
        return threads.first
    }

    var headline: String {
        if !exceptionType.isEmpty { return exceptionType }
        if !termination.isEmpty { return termination }
        return "未知异常"
    }
}

// MARK: - 解析

enum CrashLogParser {

    static func parse(text: String, fileName: String, fileSize: Int) -> CrashReport? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("{") {
            if let report = parseIPS(text: trimmed, fileName: fileName, fileSize: fileSize) {
                return report
            }
        }
        return parseLegacy(text: text, fileName: fileName, fileSize: fileSize)
    }

    // MARK: 新版 IPS（两段 JSON）

    private static func parseIPS(text: String, fileName: String, fileSize: Int) -> CrashReport? {
        var headerText = ""
        var bodyText = text
        if let newline = text.firstIndex(of: "\n") {
            headerText = String(text[text.startIndex..<newline])
            bodyText = String(text[text.index(after: newline)...])
        }

        var header: [String: Any] = [:]
        if let data = headerText.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            header = object
        }

        var body: [String: Any] = [:]
        if let data = bodyText.data(using: .utf8),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            body = object
        }
        if body.isEmpty {
            // 有些 .ips 只有一段 JSON
            if let data = text.data(using: .utf8),
               let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                body = object
                if header.isEmpty { header = object }
            }
        }
        guard !body.isEmpty || !header.isEmpty else { return nil }

        let exception = body["exception"] as? [String: Any] ?? [:]
        let termination = body["termination"] as? [String: Any] ?? [:]
        let bundleInfo = body["bundleInfo"] as? [String: Any] ?? [:]
        let osInfo = body["osVersion"] as? [String: Any] ?? [:]

        let appName = string(header["app_name"]) ?? string(body["procName"]) ?? "未知 App"
        let bundleID = string(header["bundleID"]) ?? string(bundleInfo["CFBundleIdentifier"]) ?? "—"
        let appVersion = string(header["app_version"]) ?? string(bundleInfo["CFBundleShortVersionString"]) ?? "—"
        let buildVersion = string(header["build_version"]) ?? string(bundleInfo["CFBundleVersion"]) ?? "—"

        var osVersion = string(header["os_version"]) ?? ""
        if osVersion.isEmpty {
            let train = string(osInfo["train"]) ?? ""
            let build = string(osInfo["build"]) ?? ""
            osVersion = train + (build.isEmpty ? "" : " (\(build))")
        }
        let deviceModel = string(body["modelCode"]) ?? string(body["deviceModel"]) ?? "—"
        let cpuType = string(body["cpuType"]) ?? "—"
        let incidentID = string(header["incident_id"]) ?? string(body["incident"]) ?? "—"
        let capturedAt = string(body["captureTime"]) ?? string(header["timestamp"]) ?? "—"
        let launchedAt = string(body["procLaunch"]) ?? "—"
        let uptimeValue = doubleValue(body["uptime"])
        let uptime = uptimeValue.map { Humanize.duration($0 / 1000.0) } ?? "—"

        let exceptionType = string(exception["type"]) ?? ""
        let exceptionSubtype = string(exception["subtype"]) ?? ""
        let exceptionCodes = string(exception["codes"]) ?? codesString(exception["rawCodes"])
        let signal = string(exception["signal"]) ?? ""

        var terminationText = ""
        if !termination.isEmpty {
            let namespace = string(termination["namespace"]) ?? ""
            let indicator = string(termination["indicator"]) ?? ""
            let code = intValue(termination["code"]).map(String.init) ?? ""
            let parts = [namespace, indicator, code.isEmpty ? "" : "code " + code]
                .filter { !$0.isEmpty }
            terminationText = parts.joined(separator: " · ")
            if let reasons = termination["reasons"] as? [String], !reasons.isEmpty {
                terminationText += " · " + reasons.joined(separator: " / ")
            }
        }

        let faultingThread = intValue(body["faultingThread"]) ?? -1
        let imagesRaw = body["usedImages"] as? [[String: Any]] ?? []
        var images: [CrashImage] = []
        for image in imagesRaw {
            let base = uintValue(image["base"])
            let size = uintValue(image["size"])
            images.append(CrashImage(name: string(image["name"]) ?? string(image["CFBundleIdentifier"]) ?? "镜像",
                                     path: string(image["path"]) ?? "",
                                     uuid: string(image["uuid"]) ?? "",
                                     base: base.map { Humanize.hex($0) } ?? "—",
                                     size: size.map { Humanize.byteString($0) } ?? "—",
                                     arch: string(image["arch"]) ?? "—"))
        }

        let threadsRaw = body["threads"] as? [[String: Any]] ?? []
        var threads: [CrashThread] = []
        for (offset, thread) in threadsRaw.enumerated() {
            let triggered = boolValue(thread["triggered"]) ?? false
            let framesRaw = thread["frames"] as? [[String: Any]] ?? []
            var frames: [CrashFrame] = []
            for (frameIndex, frame) in framesRaw.enumerated() {
                let imageIndex = intValue(frame["imageIndex"]) ?? -1
                let imageName: String
                let imagePath: String
                if imageIndex >= 0 && imageIndex < images.count {
                    imageName = images[imageIndex].name
                    imagePath = images[imageIndex].path
                } else {
                    imageName = "未知镜像"
                    imagePath = ""
                }
                let symbol = string(frame["symbol"]) ?? ""
                let file = string(frame["sourceFile"]) ?? string(frame["file"]) ?? ""
                let line = intValue(frame["sourceLine"]) ?? intValue(frame["line"])
                let imageOffset = uintValue(frame["imageOffset"])
                frames.append(CrashFrame(index: frameIndex,
                                         imageName: imageName,
                                         imagePath: imagePath,
                                         symbol: symbol.isEmpty ? "（无符号，仅地址）" : symbol,
                                         file: file,
                                         line: line,
                                         offset: imageOffset.map { Humanize.hex($0) } ?? "—"))
            }
            threads.append(CrashThread(index: intValue(thread["id"]) ?? offset,
                                       name: string(thread["name"]) ?? "",
                                       queue: string(thread["queue"]) ?? "",
                                       isTriggered: triggered,
                                       frames: frames))
        }

        let diagnosis = diagnose(exceptionType: exceptionType,
                                 subtype: exceptionSubtype,
                                 termination: terminationText,
                                 signal: signal,
                                 thread: threads.first(where: { $0.isTriggered }),
                                 images: images)

        return CrashReport(fileName: fileName,
                           fileSize: fileSize,
                           format: "新版 .ips（JSON 分段）",
                           appName: appName,
                           bundleID: bundleID,
                           appVersion: appVersion,
                           buildVersion: buildVersion,
                           osVersion: osVersion.isEmpty ? "—" : osVersion,
                           deviceModel: deviceModel,
                           cpuType: cpuType,
                           incidentID: incidentID,
                           capturedAt: capturedAt,
                           launchedAt: launchedAt,
                           uptime: uptime,
                           exceptionType: exceptionType.isEmpty ? "—" : exceptionType,
                           exceptionSubtype: exceptionSubtype.isEmpty ? "—" : exceptionSubtype,
                           exceptionCodes: exceptionCodes.isEmpty ? "—" : exceptionCodes,
                           signal: signal.isEmpty ? "—" : signal,
                           termination: terminationText.isEmpty ? "—" : terminationText,
                           faultingThread: faultingThread,
                           threads: threads,
                           images: images,
                           diagnosis: diagnosis,
                           rawText: prettyJSON(text: text))
    }

    // MARK: 旧版 .crash 文本

    private static func parseLegacy(text: String, fileName: String, fileSize: Int) -> CrashReport? {
        let lines = text.components(separatedBy: .newlines)
        func value(after prefix: String) -> String {
            for line in lines {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix(prefix) {
                    var rest = String(trimmed.dropFirst(prefix.count))
                    rest = rest.trimmingCharacters(in: .whitespaces)
                    return rest
                }
            }
            return ""
        }

        let appName = value(after: "Process:").components(separatedBy: "[").first?.trimmingCharacters(in: .whitespaces) ?? ""
        let bundleID = value(after: "Identifier:")
        let appVersion = value(after: "Version:")
        let osVersion = value(after: "OS Version:")
        let deviceModel = value(after: "Hardware Model:")
        let incidentID = value(after: "Incident Identifier:")
        let capturedAt = value(after: "Date/Time:")
        let exceptionType = value(after: "Exception Type:")
        let exceptionCodes = value(after: "Exception Codes:")
        let exceptionSubtype = value(after: "Exception Subtype:")
        let termination = value(after: "Termination Reason:")
        let crashThreadText = value(after: "Crashed Thread:")
        let faultingThread = Int(crashThreadText.components(separatedBy: " ").first ?? "") ?? -1

        var threads: [CrashThread] = []
        var images: [CrashImage] = []
        var currentIndex: Int? = nil
        var currentName = ""
        var currentQueue = ""
        var currentTriggered = false
        var currentFrames: [CrashFrame] = []
        var inImages = false

        func flushThread() {
            guard let index = currentIndex else { return }
            threads.append(CrashThread(index: index,
                                       name: currentName,
                                       queue: currentQueue,
                                       isTriggered: currentTriggered,
                                       frames: currentFrames))
            currentIndex = nil
            currentName = ""
            currentQueue = ""
            currentTriggered = false
            currentFrames = []
        }

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("Binary Images:") {
                flushThread()
                inImages = true
                continue
            }
            if trimmed.hasPrefix("Thread ") && trimmed.contains(":") && !inImages {
                flushThread()
                let head = trimmed.replacingOccurrences(of: ":", with: "")
                let parts = head.components(separatedBy: " ")
                if parts.count >= 2, let index = Int(parts[1]) {
                    currentIndex = index
                } else {
                    currentIndex = threads.count
                }
                currentTriggered = head.contains("Crashed")
                if let range = trimmed.range(of: "name: ") {
                    let tail = String(trimmed[range.upperBound...])
                    currentName = tail.components(separatedBy: " ").first ?? ""
                }
                if let range = trimmed.range(of: "DispatchQueue: ") {
                    currentQueue = String(trimmed[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                }
                continue
            }
            if inImages {
                // 0x104be4000 - 0x104be7fff Demo arm64  <uuid> /path
                if let range = trimmed.range(of: " - ") , trimmed.hasPrefix("0x") {
                    let left = String(trimmed[..<range.lowerBound])
                    _ = left
                    let rest = String(trimmed[range.upperBound...])
                    let parts = rest.components(separatedBy: " ")
                    if parts.count >= 2 {
                        let name = parts[1]
                        let arch = parts.count >= 3 ? parts[2] : "—"
                        images.append(CrashImage(name: name, path: trimmed, uuid: "", base: left, size: "—", arch: arch))
                    }
                }
                continue
            }
            if currentIndex != nil {
                // 0   Demo   0x0000000100003f00 main + 12
                let parts = trimmed.components(separatedBy: "\t").filter { !$0.isEmpty }
                let pieces: [String]
                if parts.count >= 2 {
                    pieces = parts
                } else {
                    let spaced = trimmed.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
                    pieces = spaced
                }
                if let first = pieces.first, let frameNumber = Int(first), frameNumber < 512 {
                    var imageName = ""
                    var address = ""
                    var symbolParts: [String] = []
                    var index = 1
                    // 跳过可能被空格拆开的编号行
                    while index < pieces.count && pieces[index].isEmpty { index += 1 }
                    if index < pieces.count, pieces[index].hasPrefix("0x") == false, Int(pieces[index]) == nil {
                        imageName = pieces[index]
                        index += 1
                    }
                    if index < pieces.count, pieces[index].hasPrefix("0x") {
                        address = pieces[index]
                        index += 1
                    }
                    while index < pieces.count {
                        symbolParts.append(pieces[index])
                        index += 1
                    }
                    let symbol = symbolParts.joined(separator: " ").trimmingCharacters(in: .whitespaces)
                    if !imageName.isEmpty || !address.isEmpty {
                        currentFrames.append(CrashFrame(index: frameNumber,
                                                        imageName: imageName.isEmpty ? "—" : imageName,
                                                        imagePath: "",
                                                        symbol: symbol.isEmpty ? "（仅地址）" : symbol,
                                                        file: "",
                                                        line: nil,
                                                        offset: address.isEmpty ? "—" : address))
                    }
                }
            }
        }
        flushThread()

        if appName.isEmpty && threads.isEmpty && images.isEmpty {
            return nil
        }

        let diagnosis = diagnose(exceptionType: exceptionType,
                                 subtype: exceptionSubtype,
                                 termination: termination,
                                 signal: exceptionCodes,
                                 thread: threads.first(where: { $0.isTriggered }),
                                 images: images)

        return CrashReport(fileName: fileName,
                           fileSize: fileSize,
                           format: "旧版 .crash 文本",
                           appName: appName.isEmpty ? "未知 App" : appName,
                           bundleID: bundleID.isEmpty ? "—" : bundleID,
                           appVersion: appVersion.isEmpty ? "—" : appVersion,
                           buildVersion: "—",
                           osVersion: osVersion.isEmpty ? "—" : osVersion,
                           deviceModel: deviceModel.isEmpty ? "—" : deviceModel,
                           cpuType: "—",
                           incidentID: incidentID.isEmpty ? "—" : incidentID,
                           capturedAt: capturedAt.isEmpty ? "—" : capturedAt,
                           launchedAt: "—",
                           uptime: "—",
                           exceptionType: exceptionType.isEmpty ? "—" : exceptionType,
                           exceptionSubtype: exceptionSubtype.isEmpty ? "—" : exceptionSubtype,
                           exceptionCodes: exceptionCodes.isEmpty ? "—" : exceptionCodes,
                           signal: "—",
                           termination: termination.isEmpty ? "—" : termination,
                           faultingThread: faultingThread,
                           threads: threads,
                           images: images,
                           diagnosis: diagnosis,
                           rawText: text)
    }

    // MARK: 诊断

    static func diagnose(exceptionType: String,
                         subtype: String,
                         termination: String,
                         signal: String,
                         thread: CrashThread?,
                         images: [CrashImage]) -> [String] {
        let combined = (exceptionType + " " + subtype + " " + termination + " " + signal).uppercased()
        var result: [String] = []

        if combined.contains("BAD_ACCESS") || combined.contains("KERN_INVALID_ADDRESS") || combined.contains("SIGSEGV") {
            result.append("这是「访问了不该访问的内存」：最常见是对象已经释放还被使用（野指针），或把 nil 当成有值强行解包。")
            result.append("排查顺序：看崩溃线程最上面一帧属于哪个类/文件 → 检查那里的可选值解包、数组下标、闭包里的 self 是否已释放。")
            result.append("Xcode 调试时打开 Scheme → Diagnostics → Zombie Objects，能直接指出被过度释放的对象。")
        } else if combined.contains("0X8BADF00D") || combined.contains("WATCHDOG") {
            result.append("0x8badf00d 是看门狗杀进程：主线程在限定时间内没有启动完成或卡住不响应。")
            result.append("常见原因：启动时同步读大文件、等网络、做大量计算。把这些工作移到后台队列，先把界面显示出来。")
            result.append("也检查后台任务是否超时（beginBackgroundTask 到期前必须调用 endBackgroundTask）。")
        } else if combined.contains("0XC00010FF") || combined.contains("THERMAL") {
            result.append("0xc00010ff 是过热保护：设备温度过高时系统主动杀掉耗电大的 App，不是代码 bug。")
            result.append("让设备降温、避免边充电边跑重负载，再复测。")
        } else if combined.contains("0XDEAD10CC") {
            result.append("0xdead10cc 表示进入后台时还握着系统资源（文件锁、数据库事务），被系统强制终止。")
            result.append("在 applicationDidEnterBackground 里结束文件访问与事务，或用后台任务正确申请时间。")
        } else if combined.contains("JETSAM") || combined.contains("MEMORYSTATUS") {
            result.append("这是内存被系统回收（Jetsam），不是普通崩溃：App 占用超过当前证书与机型的上限。")
            result.append("用本 App 的「内存探针」测一下真实天花板，并检查大图降采样、缓存是否及时释放。")
        } else if combined.contains("SIGABRT") || combined.contains("NSINTERNALINCONSISTENCY") || combined.contains("UNCAUGHT") {
            result.append("SIGABRT 通常是代码主动 abort：未捕获的 Swift/Objective-C 异常、断言失败、fatalError。")
            result.append("往上找「Last Exception Backtrace」或控制台里的异常原因；数组越界与强制解包 nil 是常客。")
        } else if combined.contains("EXC_BREAKPOINT") || combined.contains("SIGTRAP") {
            result.append("EXC_BREAKPOINT 多半是 Swift 运行时检查失败：数组越界、强制解包 nil、溢出、fatalError。")
            result.append("看最上面一帧的符号，通常就是出错的那一行。")
        } else if combined.contains("DYLD") || combined.contains("LIBRARY NOT LOADED") {
            result.append("dyld 在 App 启动前就失败了：依赖的动态库缺失、架构不对、或签名不合法。")
            result.append("自签时确认内嵌 Framework 也一起重签；检查 LC_LOAD_DYLIB 列表与 @rpath 设置。")
        } else if combined.contains("TERMINATION") || combined.contains("SIGNAL") {
            result.append("进程被系统或信号终止。先看「终止原因 / Termination Reason」的具体代码，再对照术语白话卡。")
        } else {
            result.append("没有匹配到常见异常模式。建议先看崩溃线程最上面的 3 帧，确认属于哪个模块。")
            result.append("如果所有帧都是系统库（libsystem、UIKit），问题多半在你的回调里，往上找第一帧属于 App 的符号。")
        }

        if let thread = thread, !thread.frames.isEmpty {
            let top = thread.frames.prefix(2).map { $0.imageName + " · " + $0.symbol }.joined(separator: " → ")
            result.append("崩溃线程最上面两帧：" + top)
        }
        if images.isEmpty {
            result.append("日志里没有镜像列表，可能被截断；完整的 .ips 才有 usedImages 段。")
        }

        return result
    }

    // MARK: 辅助

    private static func string(_ value: Any?) -> String? {
        if let string = value as? String, !string.isEmpty { return string }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }

    private static func intValue(_ value: Any?) -> Int? {
        if let int = value as? Int { return int }
        if let number = value as? NSNumber { return number.intValue }
        if let string = value as? String { return Int(string) }
        return nil
    }

    private static func doubleValue(_ value: Any?) -> Double? {
        if let double = value as? Double { return double }
        if let number = value as? NSNumber { return number.doubleValue }
        return nil
    }

    private static func uintValue(_ value: Any?) -> UInt64? {
        if let number = value as? NSNumber { return number.uint64Value }
        if let int = value as? Int { return UInt64(max(0, int)) }
        if let string = value as? String, let parsed = UInt64(string) { return parsed }
        return nil
    }

    private static func boolValue(_ value: Any?) -> Bool? {
        if let bool = value as? Bool { return bool }
        if let number = value as? NSNumber { return number.boolValue }
        return nil
    }

    private static func codesString(_ value: Any?) -> String {
        if let array = value as? [NSNumber] {
            return array.map { Humanize.hex($0.uint64Value) }.joined(separator: ", ")
        }
        return ""
    }

    private static func prettyJSON(text: String) -> String {
        guard let data = text.data(using: .utf8) else { return text }
        // 分段 JSON 原样返回，避免破坏可读性
        if let object = try? JSONSerialization.jsonObject(with: data),
           let pretty = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]) {
            return String(data: pretty, encoding: .utf8) ?? text
        }
        return text
    }
}
