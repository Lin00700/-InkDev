import Foundation

// MARK: - 数据模型

struct IPAAppInfo {
    let displayName: String
    let bundleID: String
    let shortVersion: String
    let buildVersion: String
    let minimumOS: String
    let executable: String
    let deviceFamilies: [String]
    let urlSchemes: [String]
    let supportedPlatforms: [String]
    let plistJSON: String?
    let embeddedProfileName: String?
    let embeddedProfileDaysLeft: Int?
    let embeddedProfileExpired: Bool
}

struct IPAExtensionInfo: Identifiable {
    let id = UUID()
    let path: String
    let bundleID: String
    let name: String
    let version: String
    let build: String
    let minimumOS: String
    let kind: String
    let entitlements: [String: Any]
    let architecture: String
    let cryptid: Int?
}

struct IPABinaryInfo: Identifiable {
    let id = UUID()
    let path: String
    let size: Int
    let machO: MachOInfo?
}

struct IPAAnalysis {
    let fileName: String
    let fileSize: Int
    let entryCount: Int
    let app: IPAAppInfo
    let extensions: [IPAExtensionInfo]
    let binaries: [IPABinaryInfo]
    let entitlements: [String: Any]
    let entitlementsSource: String
    let largestFiles: [(name: String, size: Int)]
    let frameworkNames: [String]
    let warnings: [String]
    let hasSwiftSupport: Bool
    let hasSCInfo: Bool
    let archiveComment: String
    let binariesScanned: Int

    var mainBinary: IPABinaryInfo? { binaries.first }
}

// MARK: - 解析

enum IPAAnalyzer {

    static func analyze(url: URL) -> (analysis: IPAAnalysis?, error: String?) {
        guard let data = FileStore.data(url) else {
            return (nil, "读不到文件。可能它还在 iCloud 里没下载完，先到「文件」App 里点开一次。")
        }
        guard data.looksLikeZip else {
            return (nil, "这不是一个 ZIP/IPA 包（开头不是 PK）。确认选的是 .ipa，而不是 .app 文件夹或描述文件。")
        }
        guard let archive = ZipArchive(data: data) else {
            return (nil, "能读到文件，但 ZIP 中央目录损坏或使用了不支持的 ZIP64 格式。换一个包试试。")
        }
        return analyze(archive: archive, fileName: url.lastPathComponent)
    }

    static func analyze(archive: ZipArchive, fileName: String) -> (analysis: IPAAnalysis?, error: String?) {
        let entries = archive.entries
        let payloadPrefix = "Payload/"
        // 有些包不写显式的目录条目，所以从任意一条位于 .app/ 内的文件反推 App 根目录
        guard let sampleEntry = entries.first(where: {
            $0.name.hasPrefix(payloadPrefix) && $0.name.contains(".app/")
        }) else {
            return (nil, "包结构不像 IPA：没有找到 Payload/xxx.app 目录。可能是 .app 的普通压缩包或别的 zip。")
        }
        let afterPayload = String(sampleEntry.name.dropFirst(payloadPrefix.count))
        guard let appRange = afterPayload.range(of: ".app/") else {
            return (nil, "包结构不像 IPA：Payload 下没有 .app 目录。")
        }
        let appNameOnDisk = String(afterPayload[..<appRange.lowerBound]) + ".app"
        let appPath = payloadPrefix + appNameOnDisk + "/"

        // Info.plist
        let infoPath = appPath + "Info.plist"
        guard let infoEntry = archive.entry(named: infoPath),
              let infoData = archive.extract(infoEntry) else {
            return (nil, "找不到主 App 的 Info.plist，包可能被裁切过。")
        }
        var infoFormat = PropertyListSerialization.PropertyListFormat.binary
        guard let infoObject = try? PropertyListSerialization.propertyList(from: infoData, options: [], format: &infoFormat),
              let info = infoObject as? [String: Any] else {
            return (nil, "Info.plist 解析失败，可能不是合法的属性列表。")
        }

        let displayName = (info["CFBundleDisplayName"] as? String)
            ?? (info["CFBundleName"] as? String)
            ?? appNameOnDisk.replacingOccurrences(of: ".app", with: "")
        let bundleID = (info["CFBundleIdentifier"] as? String) ?? "—"
        let shortVersion = (info["CFBundleShortVersionString"] as? String) ?? "—"
        let buildVersion = (info["CFBundleVersion"] as? String) ?? "—"
        let minimumOS = (info["MinimumOSVersion"] as? String) ?? "—"
        let executable = (info["CFBundleExecutable"] as? String) ?? ""
        let familiesRaw = info["UIDeviceFamily"] as? [Int] ?? []
        let families = familiesRaw.map { value -> String in
            switch value {
            case 1: return "iPhone"
            case 2: return "iPad"
            case 3: return "Apple TV"
            case 6: return "Apple Watch"
            default: return "系列 \(value)"
            }
        }
        let platforms = info["CFBundleSupportedPlatforms"] as? [String] ?? []

        var schemes: [String] = []
        if let urlTypes = info["CFBundleURLTypes"] as? [[String: Any]] {
            for type in urlTypes {
                if let list = type["CFBundleURLSchemes"] as? [String] {
                    schemes.append(contentsOf: list)
                }
            }
        }

        let infoJSON = FormatTool.prettyJSON(infoData)

        // 内嵌描述文件
        var profileName: String? = nil
        var profileDays: Int? = nil
        var profileExpired = false
        var embeddedEntitlements: [String: Any] = [:]
        if let profileEntry = archive.entry(named: appPath + "embedded.mobileprovision"),
           let profileData = archive.extract(profileEntry),
           let profile = ProvisioningParser.parse(data: profileData, fileName: "embedded.mobileprovision") {
            profileName = profile.name
            profileDays = profile.daysLeft
            profileExpired = profile.isExpired
            embeddedEntitlements = profile.entitlements
        }

        let app = IPAAppInfo(displayName: displayName,
                             bundleID: bundleID,
                             shortVersion: shortVersion,
                             buildVersion: buildVersion,
                             minimumOS: minimumOS,
                             executable: executable,
                             deviceFamilies: families,
                             urlSchemes: schemes,
                             supportedPlatforms: platforms,
                             plistJSON: infoJSON,
                             embeddedProfileName: profileName,
                             embeddedProfileDaysLeft: profileDays,
                             embeddedProfileExpired: profileExpired)

        // 扩展
        var extensionPaths: [String] = []
        for entry in entries where entry.name.hasPrefix(appPath) && entry.name.contains(".appex/") {
            let components = entry.name.components(separatedBy: "/")
            if let index = components.firstIndex(where: { $0.hasSuffix(".appex") }) {
                let path = components[0...index].joined(separator: "/") + "/"
                if !extensionPaths.contains(path) { extensionPaths.append(path) }
            }
        }

        var extensions: [IPAExtensionInfo] = []
        for path in extensionPaths {
            guard let entry = archive.entry(named: path + "Info.plist"),
                  let data = archive.extract(entry) else { continue }
            var format = PropertyListSerialization.PropertyListFormat.binary
            guard let object = try? PropertyListSerialization.propertyList(from: data, options: [], format: &format),
                  let dict = object as? [String: Any] else { continue }
            let extBundle = (dict["CFBundleIdentifier"] as? String) ?? "—"
            let extName = (dict["CFBundleDisplayName"] as? String) ?? (dict["CFBundleName"] as? String) ?? path
            let extVersion = (dict["CFBundleShortVersionString"] as? String) ?? "—"
            let extBuild = (dict["CFBundleVersion"] as? String) ?? "—"
            let extMin = (dict["MinimumOSVersion"] as? String) ?? "—"
            let extExec = (dict["CFBundleExecutable"] as? String) ?? ""

            var kind = "扩展"
            if let extensionDict = dict["NSExtension"] as? [String: Any],
               let point = extensionDict["NSExtensionPointIdentifier"] as? String {
                kind = extensionKind(point)
            }

            var arch = "—"
            var cryptidValue: Int? = nil
            if !extExec.isEmpty,
               let binaryEntry = archive.entry(named: path + extExec),
               let binaryData = archive.extract(binaryEntry),
               let machO = MachOParser.parse(data: binaryData, fileName: extExec),
               let primary = machO.primary {
                arch = primary.archName
                cryptidValue = primary.cryptid.map { Int($0) }
            }

            extensions.append(IPAExtensionInfo(path: path,
                                               bundleID: extBundle,
                                               name: extName,
                                               version: extVersion,
                                               build: extBuild,
                                               minimumOS: extMin,
                                               kind: kind,
                                               entitlements: [:],
                                               architecture: arch,
                                               cryptid: cryptidValue))
        }

        // 主二进制与动态库
        var binaries: [IPABinaryInfo] = []
        var scanned = 0
        if !executable.isEmpty, let entry = archive.entry(named: appPath + executable) {
            if let binaryData = archive.extract(entry) {
                binaries.append(IPABinaryInfo(path: appPath + executable,
                                              size: Int(entry.uncompressedSize),
                                              machO: MachOParser.parse(data: binaryData, fileName: executable)))
                scanned += 1
            }
        }
        // 扩展的主二进制
        for extensionPath in extensionPaths {
            guard scanned < 12 else { break }
            if let infoEntry = archive.entry(named: extensionPath + "Info.plist"),
               let data = archive.extract(infoEntry) {
                var format = PropertyListSerialization.PropertyListFormat.binary
                if let object = try? PropertyListSerialization.propertyList(from: data, options: [], format: &format),
                   let dict = object as? [String: Any],
                   let exec = dict["CFBundleExecutable"] as? String,
                   let entry = archive.entry(named: extensionPath + exec),
                   let binaryData = archive.extract(entry) {
                    binaries.append(IPABinaryInfo(path: extensionPath + exec,
                                                  size: Int(entry.uncompressedSize),
                                                  machO: MachOParser.parse(data: binaryData, fileName: exec)))
                    scanned += 1
                }
            }
        }
        // 体积较大的 dylib / framework 主文件
        let dylibEntries = entries
            .filter { !$0.isDirectory && ($0.name.hasSuffix(".dylib") || $0.name.contains(".framework/")) }
            .filter { !$0.name.hasSuffix(".plist") && !$0.name.hasSuffix(".h") && !$0.name.hasSuffix(".modulemap") }
            .sorted { $0.uncompressedSize > $1.uncompressedSize }
        for entry in dylibEntries {
            guard scanned < 16 else { break }
            let components = entry.name.components(separatedBy: "/")
            let fileNamePart = components.last ?? ""
            if fileNamePart.hasSuffix(".dylib") || (components.count >= 2 && fileNamePart == components[components.count - 2].replacingOccurrences(of: ".framework", with: "")) {
                guard let binaryData = archive.extract(entry) else { continue }
                if !binaryData.looksLikeMachO { continue }
                if binaries.contains(where: { $0.path == entry.name }) { continue }
                binaries.append(IPABinaryInfo(path: entry.name,
                                              size: Int(entry.uncompressedSize),
                                              machO: MachOParser.parse(data: binaryData, fileName: fileNamePart)))
                scanned += 1
            }
        }

        // 权限：优先主二进制签名，其次内嵌描述文件
        var entitlements: [String: Any] = [:]
        var entitlementsSource = "未找到"
        if let machO = binaries.first?.machO, let dict = machO.entitlements {
            entitlements = dict
            entitlementsSource = "主二进制的代码签名"
        } else if !embeddedEntitlements.isEmpty {
            entitlements = embeddedEntitlements
            entitlementsSource = "内嵌描述文件"
        }

        // 体积排行
        let largest = archive.largestEntries.prefix(12).map { (name: $0.name, size: Int($0.uncompressedSize)) }

        // 框架名
        var frameworks: [String] = []
        for entry in entries where entry.name.contains(".framework/") {
            let components = entry.name.components(separatedBy: "/")
            if let index = components.firstIndex(where: { $0.hasSuffix(".framework") }) {
                let name = components[index].replacingOccurrences(of: ".framework", with: "")
                if !frameworks.contains(name) { frameworks.append(name) }
            }
        }

        let hasSwiftSupport = entries.contains { $0.name.hasPrefix("SwiftSupport/") }
        let hasSCInfo = entries.contains { $0.name.hasPrefix("SC_Info/") }

        // 体检结论
        var warnings: [String] = []
        if let primary = binaries.first?.machO?.primary {
            if !primary.archName.contains("arm64") {
                warnings.append("主二进制不是 arm64（当前：\(primary.archName)），真机装不上。")
            }
            if let crypt = primary.cryptid, crypt != 0 {
                warnings.append("主二进制 cryptid = \(crypt)，表示它被 App Store 加密（FairPlay）。重签不会解密，需要先脱壳。")
            }
            if primary.codeSignatureSize == nil || primary.codeSignatureSize == 0 {
                warnings.append("主二进制没有代码签名段（LC_CODE_SIGNATURE），多半是自行编译或已被剥签名。")
            }
            if let minOS = primary.minimumOS, let infoMin = Double(minimumOS), let machMin = Double(minOS), machMin > infoMin {
                warnings.append("Mach-O 里的最低系统（\(minOS)）比 Info.plist 的（\(minimumOS)）新，低版本手机会启动失败。")
            }
        } else {
            warnings.append("没能解析主二进制，可能包内可执行文件缺失或格式特殊。")
        }
        if profileName == nil {
            warnings.append("包内没有 embedded.mobileprovision：这是未签名 / 已剥离签名的包，自签前签名工具会补上。")
        } else if profileExpired {
            warnings.append("内嵌描述文件已过期（\(profileName ?? "")），装上也无法启动。")
        }
        if hasSCInfo {
            warnings.append("包含 SC_Info：这是 App Store 加密包的痕迹，重签后依然无法运行。")
        }
        if schemes.isEmpty {
            warnings.append("没有注册 URL Scheme，外部无法通过链接唤起它。")
        }

        let analysis = IPAAnalysis(fileName: fileName,
                                   fileSize: archive.totalSize,
                                   entryCount: entries.count,
                                   app: app,
                                   extensions: extensions,
                                   binaries: binaries,
                                   entitlements: entitlements,
                                   entitlementsSource: entitlementsSource,
                                   largestFiles: Array(largest),
                                   frameworkNames: frameworks,
                                   warnings: warnings,
                                   hasSwiftSupport: hasSwiftSupport,
                                   hasSCInfo: hasSCInfo,
                                   archiveComment: archive.archiveComment,
                                   binariesScanned: scanned)
        return (analysis, nil)
    }

    static func extensionKind(_ pointIdentifier: String) -> String {
        switch pointIdentifier {
        case "com.apple.widgetkit-extension": return "桌面小组件"
        case "com.apple.keyboard-service": return "键盘"
        case "com.apple.share-services": return "分享"
        case "com.apple.networkextension.packet-tunnel": return "VPN（数据包隧道）"
        case "com.apple.networkextension.app-proxy": return "VPN（应用代理）"
        case "com.apple.networkextension.filter-data": return "内容过滤"
        case "com.apple.intents-service": return "快捷指令 / Siri"
        case "com.apple.intents-ui-service": return "快捷指令 UI"
        case "com.apple.notification-service-extension": return "通知服务"
        case "com.apple.notification-content-extension": return "通知内容"
        case "com.apple.background-asset-downloader-extension": return "后台资源下载"
        case "com.apple.fileprovider-nonui": return "文件提供者"
        case "com.apple.quicklook.preview": return "快速预览"
        case "com.apple.Safari.extension": return "Safari 扩展"
        case "com.apple.messages.extension": return "信息扩展"
        case "com.apple.callkit.call-directory": return "来电识别"
        case "com.apple.authentication-services-credential-provider-ui": return "密码自动填充"
        default: return pointIdentifier.isEmpty ? "扩展" : pointIdentifier
        }
    }
}
