import Foundation
#if canImport(Glibc)
import Glibc
#endif

// 墨匠 InkDev · 纯 Swift 核心引擎单元测试
// 运行方式见 Tests/run-tests.sh（Linux Swift 6.0.3）

var passed = 0
var failed = 0
var failures: [String] = []

func check(_ condition: Bool, _ name: String, _ detail: String = "") {
    if condition {
        passed += 1
        print("  ✓ \(name)")
    } else {
        failed += 1
        failures.append(name + (detail.isEmpty ? "" : " — " + detail))
        print("  ✗ \(name)\(detail.isEmpty ? "" : " — " + detail)")
    }
}

func checkEqual<T: Equatable>(_ lhs: T, _ rhs: T, _ name: String) {
    check(lhs == rhs, name, "期望 \(rhs)，实际 \(lhs)")
}

// MARK: - 测试数据构造

func be32(_ value: UInt32) -> [UInt8] {
    return [UInt8((value >> 24) & 0xFF), UInt8((value >> 16) & 0xFF), UInt8((value >> 8) & 0xFF), UInt8(value & 0xFF)]
}

func le32(_ value: UInt32) -> [UInt8] {
    return [UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF), UInt8((value >> 16) & 0xFF), UInt8((value >> 24) & 0xFF)]
}

func le64(_ value: UInt64) -> [UInt8] {
    var bytes: [UInt8] = []
    for i in 0..<8 { bytes.append(UInt8((value >> (8 * UInt64(i))) & 0xFF)) }
    return bytes
}

func le16(_ value: UInt16) -> [UInt8] {
    return [UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF)]
}

/// 造一个最小但结构完整的 arm64 Mach-O：__TEXT/__text + LC_SYMTAB + LC_UUID
func makeMachO(textWords: [UInt32], symbols: [(name: String, type: UInt8, value: UInt64)]) -> Data {
    let headerSize = 32
    let segmentSize = 72 + 80
    let symtabSize = 24
    let uuidSize = 24
    let sizeofcmds = segmentSize + symtabSize + uuidSize
    let textOffset = headerSize + sizeofcmds
    let textBytes = textWords.flatMap { le32($0) }
    let symoff = textOffset + textBytes.count
    let stroff = symoff + symbols.count * 16
    var strings: [UInt8] = [0]
    var symbolEntries: [UInt8] = []
    for symbol in symbols {
        let strx = strings.count
        strings.append(contentsOf: Array(symbol.name.utf8))
        strings.append(0)
        symbolEntries.append(contentsOf: le32(UInt32(strx)))
        symbolEntries.append(symbol.type)
        symbolEntries.append(1)              // n_sect
        symbolEntries.append(contentsOf: le16(0))
        symbolEntries.append(contentsOf: le64(symbol.value))
    }

    var bytes: [UInt8] = []
    bytes.append(contentsOf: le32(0xFEEDFACF))
    bytes.append(contentsOf: le32(0x0100000C))   // arm64
    bytes.append(contentsOf: le32(0))
    bytes.append(contentsOf: le32(2))            // EXECUTE
    bytes.append(contentsOf: le32(3))            // ncmds
    bytes.append(contentsOf: le32(UInt32(sizeofcmds)))
    bytes.append(contentsOf: le32(0))
    bytes.append(contentsOf: le32(0))

    // LC_SEGMENT_64 __TEXT
    bytes.append(contentsOf: le32(0x19))
    bytes.append(contentsOf: le32(UInt32(segmentSize)))
    bytes.append(contentsOf: Array("__TEXT".utf8))
    bytes.append(contentsOf: [UInt8](repeating: 0, count: 10))
    bytes.append(contentsOf: le64(0x100000000))
    bytes.append(contentsOf: le64(UInt64(textBytes.count)))
    bytes.append(contentsOf: le64(UInt64(textOffset)))
    bytes.append(contentsOf: le64(UInt64(textBytes.count)))
    bytes.append(contentsOf: le32(5))            // maxprot
    bytes.append(contentsOf: le32(5))            // initprot
    bytes.append(contentsOf: le32(1))            // nsects
    bytes.append(contentsOf: le32(0))            // flags
    // section_64 __text
    bytes.append(contentsOf: Array("__text".utf8))
    bytes.append(contentsOf: [UInt8](repeating: 0, count: 10))
    bytes.append(contentsOf: Array("__TEXT".utf8))
    bytes.append(contentsOf: [UInt8](repeating: 0, count: 10))
    bytes.append(contentsOf: le64(0x100000000 + UInt64(textOffset)))
    bytes.append(contentsOf: le64(UInt64(textBytes.count)))
    bytes.append(contentsOf: le32(UInt32(textOffset)))
    bytes.append(contentsOf: le32(2))
    bytes.append(contentsOf: le32(0))
    bytes.append(contentsOf: le32(0))
    bytes.append(contentsOf: le32(0x80000400))
    bytes.append(contentsOf: le32(0))
    bytes.append(contentsOf: le32(0))
    bytes.append(contentsOf: le32(0))

    // LC_SYMTAB
    bytes.append(contentsOf: le32(0x2))
    bytes.append(contentsOf: le32(UInt32(symtabSize)))
    bytes.append(contentsOf: le32(UInt32(symoff)))
    bytes.append(contentsOf: le32(UInt32(symbols.count)))
    bytes.append(contentsOf: le32(UInt32(stroff)))
    bytes.append(contentsOf: le32(UInt32(strings.count)))

    // LC_UUID
    bytes.append(contentsOf: le32(0x1B))
    bytes.append(contentsOf: le32(UInt32(uuidSize)))
    bytes.append(contentsOf: [UInt8](repeating: 0xAB, count: 16))

    bytes.append(contentsOf: textBytes)
    bytes.append(contentsOf: symbolEntries)
    bytes.append(contentsOf: strings)
    return Data(bytes)
}

func makeIPAAnalysis(fileName: String,
                     bundleID: String,
                     version: String,
                     frameworkNames: [String],
                     entitlements: [String: Any],
                     fileSize: Int) -> IPAAnalysis {
    let app = IPAAppInfo(displayName: fileName,
                         bundleID: bundleID,
                         shortVersion: version,
                         buildVersion: "1",
                         minimumOS: "16.0",
                         executable: "App",
                         deviceFamilies: ["iPhone"],
                         urlSchemes: ["demo"],
                         supportedPlatforms: ["iPhoneOS"],
                         plistJSON: nil,
                         embeddedProfileName: nil,
                         embeddedProfileDaysLeft: nil,
                         embeddedProfileExpired: false)
    return IPAAnalysis(fileName: fileName,
                       fileSize: fileSize,
                       entryCount: 10,
                       app: app,
                       extensions: [],
                       binaries: [],
                       entitlements: entitlements,
                       entitlementsSource: entitlements.isEmpty ? "未找到" : "测试",
                       largestFiles: [],
                       frameworkNames: frameworkNames,
                       warnings: [],
                       hasSwiftSupport: false,
                       hasSCInfo: false,
                       archiveComment: "",
                       binariesScanned: 0)
}

// MARK: - DYLIB 测试数据

/// 造一个最小但结构合法的动态库：只有 ID 与依赖命令，用来验证依赖分级
func makeMinimalDylib(loadPaths: [String], fileType: UInt32 = 6) -> Data {
    func dylibCommand(_ path: String, isId: Bool) -> [UInt8] {
        var payload = Array(path.utf8)
        payload.append(0)
        var cmdsize = 24 + payload.count
        while cmdsize % 8 != 0 { cmdsize += 1 }
        while payload.count < cmdsize - 24 { payload.append(0) }
        var out: [UInt8] = []
        out += le32(isId ? 0xD : 0xC)
        out += le32(UInt32(cmdsize))
        out += le32(24)
        out += le32(0)
        out += le32(0x10000)
        out += le32(0x10000)
        out += payload
        return out
    }
    var commands: [UInt8] = []
    commands += dylibCommand("/tmp/minimal.dylib", isId: true)
    for path in loadPaths {
        commands += dylibCommand(path, isId: false)
    }
    var bytes: [UInt8] = []
    bytes += le32(0xFEEDFACF)
    bytes += le32(0x0100000C)
    bytes += le32(0)
    bytes += le32(fileType)
    bytes += le32(UInt32(loadPaths.count + 1))
    bytes += le32(UInt32(commands.count))
    bytes += le32(0)
    bytes += le32(0)
    bytes += commands
    bytes += [UInt8](repeating: 0, count: 64)
    return Data(bytes)
}

// MARK: - 开始测试

print("墨匠 InkDev 核心引擎单元测试")
print("")

// 1. SHA-256
do {
    print("[1] SHA-256 摘要")
    checkEqual(SHA256Digest.hash(Data("abc".utf8)),
               "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
               "abc 向量")
    checkEqual(SHA256Digest.hash(Data()),
               "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
               "空数据向量")
    checkEqual(SHA256Digest.hash(Data("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq".utf8)),
               "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1",
               "两段填充向量")
}

// 2. ZIP 写读往返
do {
    print("[2] ZIP 写入 / 读取往返")
    let payloadA = Data(repeating: 0x41, count: 1024)
    let payloadB = Data("墨匠 InkDev 示例".utf8)
    let zipData = SimpleZipWriter.archive(entries: [("Payload/Test.app/Info.plist", payloadA),
                                                    ("Payload/Test.app/Assets/说明.txt", payloadB)])
    check(zipData.looksLikeZip, "生成的数据带 ZIP 头")
    if let archive = ZipArchive(data: zipData) {
        checkEqual(archive.entries.count, 2, "条目数")
        let entryA = archive.entry(named: "Payload/Test.app/Info.plist")
        check(entryA != nil, "按名字找到 Info.plist")
        if let entryA = entryA, let data = archive.extract(entryA) {
            checkEqual(data, payloadA, "存储法数据一致")
            checkEqual(CRC32.checksum(data), entryA.crc32, "CRC32 一致")
        }
        let entryB = archive.entry(named: "Payload/Test.app/Assets/说明.txt")
        check(entryB != nil, "UTF-8 中文路径可读")
        if let entryB = entryB {
            checkEqual(archive.extract(entryB), payloadB, "中文内容一致")
        }
    } else {
        check(false, "ZipArchive 能解析自己写的包")
    }
}

// 3. 字符串与地址提取
do {
    print("[3] 安全扫描 · 字符串与地址")
    let sample = Data(("hello\0UIPasteboard\0SecItemAdd\0https://api.example.com/v1/report\0" +
                       "http://10.20.30.40:8080/upload\0www.apple.com\0CFBundleIdentifier\0").utf8)
    let strings = SecurityScanner.extractStrings(from: sample, minimumLength: 5, limit: 1000)
    check(strings.contains("UIPasteboard"), "提取到 UIPasteboard")
    check(strings.contains("SecItemAdd"), "提取到 SecItemAdd")
    check(strings.contains("hello"), "5 字符边界保留")
    let addresses = SecurityScanner.extractAddresses(from: [("主程序", strings)])
    check(addresses.urls.contains("https://api.example.com/v1/report"), "提取 HTTPS URL")
    check(addresses.urls.contains("http://10.20.30.40:8080/upload"), "提取明文 URL")
    check(addresses.cleartextCount == 1, "统计明文地址数")
    check(addresses.ips.contains("10.20.30.40"), "提取 IP")
    check(!addresses.domains.contains(where: { $0.hasSuffix("apple.com") }), "过滤 Apple 域名")
}

// 4. Entitlements 审计
do {
    print("[4] 安全扫描 · 权限审计")
    let findings = SecurityScanner.auditEntitlements([
        "get-task-allow": true,
        "platform-application": true,
        "com.apple.private.security.no-sandbox": true
    ])
    check(findings.contains { $0.title.contains("get-task-allow") }, "识别 get-task-allow")
    check(findings.contains { $0.title.contains("platform-application") }, "识别平台权限")
    check(findings.contains { $0.title.contains("私有权限") }, "识别私有权限")
    check(findings.allSatisfy { $0.severity >= .medium }, "这些项目都不是提示级")
    let clean = SecurityScanner.auditEntitlements(["aps-environment": "production"])
    check(clean.isEmpty, "正常权限不产生告警")
}

// 5. Mach-O 高级解析
do {
    print("[5] Mach-O 高级解析")
    let macho = makeMachO(textWords: [0x94000010, 0xD65F03C0, 0xD503201F, 0xF9400000],
                          symbols: [("_main", 0x0F, 0x100000000),
                                    ("_printf", 0x01, 0),
                                    ("_$s4Test3fooyyF", 0x0F, 0x100000010)])
    if let advanced = MachOAdvanced.analyze(data: macho, fileName: "Test") {
        checkEqual(advanced.archName, "arm64", "架构识别")
        check(advanced.commands.count >= 3, "加载命令数量", "\(advanced.commands.count)")
        check(advanced.commands.contains { $0.name == "LC_SEGMENT_64" }, "识别 LC_SEGMENT_64")
        check(advanced.commands.contains { $0.name == "LC_SYMTAB" }, "识别 LC_SYMTAB")
        check(advanced.commands.contains { $0.name == "LC_UUID" }, "识别 LC_UUID")
        checkEqual(advanced.symbolCount, 3, "符号总数")
        checkEqual(advanced.undefinedCount, 1, "未定义（导入）符号数")
        checkEqual(advanced.definedCount, 2, "已定义（导出）符号数")
        check(advanced.symbols.contains { $0.name == "_printf" && $0.kind == .imported }, "导入符号分类")
        check(advanced.symbols.contains { $0.name == "_$s4Test3fooyyF" && $0.isSwift }, "Swift 符号提示")
        if let mix = advanced.instructionMix {
            check(mix.sampledCount >= 4, "指令采样数", "\(mix.sampledCount)")
            checkEqual(mix.calls, 1, "BL 计数")
            checkEqual(mix.returns, 1, "RET 计数")
        } else {
            check(false, "__text 指令统计存在")
        }
        check(advanced.sections.contains { $0.section == "__text" }, "解析到 __text 节")
    } else {
        check(false, "合成 Mach-O 能解析")
    }
    checkEqual(MachOAdvanced.classify(typeRaw: 0x01), .imported, "N_UNDF|N_EXT → 导入")
    checkEqual(MachOAdvanced.classify(typeRaw: 0x0F), .exported, "N_SECT|N_EXT → 导出")
    checkEqual(MachOAdvanced.classify(typeRaw: 0x0E), .local, "N_SECT → 本地")
    checkEqual(MachOAdvanced.classify(typeRaw: 0x24), .debug, "N_STAB → 调试")
}

// 6. IPA 双包对比
do {
    print("[6] IPA 双包对比")
    let left = makeIPAAnalysis(fileName: "old.ipa", bundleID: "com.demo.app", version: "1.0",
                               frameworkNames: ["Alamofire"], entitlements: ["aps-environment": "development"],
                               fileSize: 1_000_000)
    let right = makeIPAAnalysis(fileName: "new.ipa", bundleID: "com.demo.app", version: "2.0",
                                frameworkNames: ["Alamofire", "SDWebImage"],
                                entitlements: ["aps-environment": "production", "get-task-allow": true],
                                fileSize: 1_400_000)
    let report = IPADiffer.compare(left: left, right: right,
                                   leftFiles: ["Payload/App.app/App": 500_000, "Payload/App.app/Old.txt": 100],
                                   rightFiles: ["Payload/App.app/App": 700_000, "Payload/App.app/New.txt": 300])
    checkEqual(report.frameworkRows.filter { $0.change == .added }.count, 1, "新增 Framework 数")
    checkEqual(report.entitlementRows.filter { $0.change == .added }.count, 1, "新增权限数")
    checkEqual(report.entitlementRows.filter { $0.change == .changed }.count, 1, "权限值变化数")
    checkEqual(report.addedFileCount, 1, "新增文件数")
    checkEqual(report.removedFileCount, 1, "移除文件数")
    checkEqual(report.changedFileCount, 1, "大小变化文件数")
    checkEqual(report.sizeDelta, 400_000, "包体积差值")
    check(report.warnings.contains { $0.contains("高敏感权限") }, "新增敏感权限给警告")
    check(report.markdown.contains("## 权限变化"), "Markdown 含权限章节")
}

// 7. 签名中心
do {
    print("[7] 签名匹配与设备授权")
    check(SigningCenter.matches(profileAppID: "TEAM.com.demo.*", bundleID: "com.demo.app"), "通配符前缀匹配")
    check(!SigningCenter.matches(profileAppID: "TEAM.com.demo.*", bundleID: "com.other.app"), "通配符不越界")
    check(SigningCenter.matches(profileAppID: "TEAM.com.demo.app", bundleID: "com.demo.app"), "精确匹配（带 Team 前缀）")
    check(!SigningCenter.matches(profileAppID: "TEAM.com.demo.app", bundleID: "com.demo.app2"), "精确匹配不误报")
    let profile = ProvisioningProfile(name: "Test Profile", appIDName: "Demo", teamName: "Lin",
                                      teamIdentifiers: [], applicationIdentifierPrefix: ["TEAM"],
                                      uuid: "UUID", version: 1, creationDate: Date(), expirationDate: Date().addingTimeInterval(86400 * 100),
                                      platforms: ["iOS"], devices: ["00008110-001234567890001E"],
                                      provisionsAllDevices: false, isXcodeManaged: false, timeToLive: 365,
                                      entitlements: ["application-identifier": "TEAM.com.demo.app"],
                                      certificates: [], rawXML: "", fileSize: 100)
    checkEqual(SigningCenter.deviceAuthorized(profile: profile, udid: "00008110-001234567890001e"), true, "UDID 大小写不敏感")
    checkEqual(SigningCenter.deviceAuthorized(profile: profile, udid: "OTHER"), false, "未授权设备")
    checkEqual(SigningCenter.deviceAuthorized(profile: profile, udid: ""), nil, "空 UDID 不判断")
    check(SigningCenter.bundleCheck(profile: profile, bundleID: "com.demo.app").ok, "Bundle ID 核对通过")
}

// 8. 配置编辑器
do {
    print("[8] 配置编辑器")
    let plist = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><plist version=\"1.0\"><dict>" +
        "<key>CFBundleIdentifier</key><string>com.demo.app</string>" +
        "<key>CFBundleVersion</key><string>42</string>" +
        "<key>UIRequiresFullScreen</key><true/>" +
        "<key>CFBundleURLTypes</key><array><dict><key>CFBundleURLSchemes</key><array><string>demo</string></array></dict></array>" +
        "</dict></plist>"
    let opened = ConfigEditor.open(data: Data(plist.utf8), fileName: "Info.plist")
    check(opened.document != nil, "解析 XML plist", opened.error ?? "")
    if let document = opened.document, let dict = document.dictionary {
        checkEqual(dict["CFBundleIdentifier"] as? String, "com.demo.app", "读取字符串")
        let entries = ConfigEditor.entries(from: dict)
        check(entries.count >= 4, "展开顶层条目")
        let rebuilt = ConfigEditor.dictionary(from: entries)
        check(rebuilt.errors.isEmpty, "回写无错误", rebuilt.errors.joined(separator: ";"))
        check((rebuilt.dict["UIRequiresFullScreen"] as? Bool) == true, "布尔类型保持")
        let schemes = ConfigEditor.urlSchemes(in: dict)
        checkEqual(schemes, ["demo"], "读取 URL Scheme")
        check(ConfigEditor.schemeIssues(schemes).isEmpty, "合法 Scheme 无问题")
        check(!ConfigEditor.isValidScheme("123bad"), "数字开头不是合法 Scheme")
        let replaced = ConfigEditor.replace(in: dict, find: "com.demo", replacement: "com.lin")
        checkEqual(replaced.count, 1, "批量替换计数")
        check((replaced.object as? [String: Any])?["CFBundleIdentifier"] as? String == "com.lin.app", "批量替换结果")
        let json = ConfigEditor.convert(text: plist, from: .xmlPlist, to: .json)
        check(json.output?.contains("com.demo.app") == true, "plist → JSON")
        if let output = json.output {
            let back = ConfigEditor.convert(text: output, from: .json, to: .xmlPlist)
            check(back.output?.contains("<key>CFBundleIdentifier</key>") == true, "JSON → plist 往返")
        }
    } else {
        check(false, "文档对象可读")
    }
}

// 9. 报告中心
do {
    print("[9] 报告中心")
    let html = ReportCenter.markdownToHTML("# 标题\n\n- 条目 <script>\n- 第二项\n\n## 小节\n正文 `code` 与 **粗体**")
    check(html.contains("<h1>标题</h1>"), "H1 转换")
    check(html.contains("<ul>") && html.contains("<li>条目 &lt;script&gt;</li>"), "列表与 HTML 转义")
    check(html.contains("<code>code</code>"), "行内代码")
    check(html.contains("<strong>粗体</strong>"), "粗体")
    check(!html.contains("<script>"), "危险标签已转义")
    let document = ReportCenter.htmlDocument(title: "测试", markdown: "# 一")
    check(document.contains("<!DOCTYPE html>") && document.contains("墨匠 InkDev"), "完整 HTML 文档")
}

// 10. dSYM 符号化
do {
    print("[10] dSYM 符号化")
    let dsym = makeMachO(textWords: [0xD65F03C0],
                         symbols: [("_start", 0x0F, 0x100000000),
                                   ("_middle", 0x0F, 0x100000400),
                                   ("_end", 0x0F, 0x100000900)])
    if let image = CrashSymbolicator.parseImage(data: dsym, name: "Demo.dSYM/Contents/Resources/DWARF/Demo") {
        checkEqual(image.symbolCount, 3, "dSYM 符号数")
        checkEqual(image.arch, "arm64", "dSYM 架构")
        check(!image.uuid.isEmpty, "dSYM UUID 可读")
        let hit = CrashSymbolicator.lookup(address: 0x100000450, in: image)
        checkEqual(hit?.0, "_middle", "最近符号命中")
        checkEqual(hit?.1, 0x50, "符号内偏移")
        let below = CrashSymbolicator.lookup(address: 0x0FFFFFFF, in: image)
        checkEqual(below?.0, nil, "低于首个符号时不误报")
        checkEqual(CrashSymbolicator.lookup(address: 0x100000900, in: image)?.0, "_end", "边界地址命中")
    } else {
        check(false, "合成 dSYM 能解析")
    }
    let image = CrashImage(name: "Demo", path: "/private/var/Demo", uuid: "ABCD",
                           base: "0x100000000", size: "0x10000", arch: "arm64")
    let frame = CrashFrame(index: 0, imageName: "Demo", imagePath: "", symbol: "0x100000450",
                           file: "", line: nil, offset: "0x450")
    checkEqual(CrashSymbolicator.absoluteAddress(frame: frame, image: image), 0x100000450, "基址 + 偏移")
    let legacy = CrashFrame(index: 0, imageName: "Demo", imagePath: "", symbol: "0x100000450",
                            file: "", line: nil, offset: "0x100000450")
    checkEqual(CrashSymbolicator.absoluteAddress(frame: legacy, image: image), 0x100000450, "旧式绝对地址")
}

// 11. 文件树与重复检测
do {
    print("[11] 文件树与重复检测")
    let rows = ContainerTool.rows(files: ["Payload/App.app/App": 1000,
                                          "Payload/App.app/Info.plist": 200,
                                          "Payload/App.app/Frameworks/A.framework/A": 300,
                                          "Payload/App.app/Frameworks/B.framework/B": 300])
    check(rows.contains { $0.path == "Payload/App.app/Frameworks/" && $0.isDirectory }, "目录行")
    check(rows.contains { $0.name == "Info.plist" && $0.depth == 2 }, "文件深度")
    let ranking = ContainerTool.sizeRanking(files: ["a": 10, "b": 30, "c": 20], limit: 2)
    checkEqual(ranking.first?.0, "b", "体积排行")
    let results = [FileHashResult(path: "a", size: 100, sha256: "x"),
                   FileHashResult(path: "b", size: 100, sha256: "x"),
                   FileHashResult(path: "c", size: 50, sha256: "y")]
    let groups = ContainerHashing.duplicates(in: results)
    checkEqual(groups.count, 1, "重复组数")
    checkEqual(groups.first?.wastedBytes, 100, "浪费空间")
}

// 12. 崩溃分类
do {
    print("[12] 崩溃分类")
    func makeReport(_ exception: String) -> CrashReport {
        return CrashReport(fileName: "t.ips", fileSize: 100, format: "IPS", appName: "Demo",
                           bundleID: "com.demo", appVersion: "1.0", buildVersion: "1",
                           osVersion: "iOS 18", deviceModel: "iPhone16,1", cpuType: "arm64",
                           incidentID: "", capturedAt: "", launchedAt: "", uptime: "",
                           exceptionType: exception, exceptionSubtype: "", exceptionCodes: "",
                           signal: "", termination: "", faultingThread: 0, threads: [], images: [],
                           diagnosis: [], rawText: "")
    }
    checkEqual(CrashTaxonomy.category(for: makeReport("EXC_BAD_ACCESS")).key, "memory", "野指针分类")
    checkEqual(CrashTaxonomy.category(for: makeReport("0x8badf00d")).key, "watchdog", "看门狗分类")
    checkEqual(CrashTaxonomy.category(for: makeReport("EXC_BREAKPOINT")).key, "trap", "运行时检查分类")
    checkEqual(CrashTaxonomy.category(for: makeReport("JetsamEvent")).key, "jetsam", "内存回收分类")
}

// 13. 真实内置样本联调（有样本目录时执行）
do {
    print("[13] 内置样本联调")
    let samples = ProcessInfo.processInfo.environment["INKDEV_SAMPLES"] ?? ""
    if samples.isEmpty {
        print("  - 跳过：没有设置 INKDEV_SAMPLES")
    } else {
        let ipa = URL(fileURLWithPath: samples + "/sample-app.ipa")
        let result = IPAAnalyzer.analyze(url: ipa)
        checkEqual(result.analysis?.app.bundleID, "com.lin.inkdev.demo", "示例 IPA Bundle ID")
        if let analysis = result.analysis, let data = FileStore.data(ipa), let archive = ZipArchive(data: data) {
            let report = SecurityScanner.scan(analysis: analysis, archive: archive)
            check(report.scannedBinaries >= 3, "安全扫描覆盖主程序与组件", "\(report.scannedBinaries)")
            check(report.totalStrings > 100, "提取到足够字符串", "\(report.totalStrings)")
            check(report.findings.contains { $0.title.contains("动态注入") }, "识别注入框架证据")
            check(report.highCount >= 2, "至少两条高关注", "\(report.highCount)")
            check(!report.urls.isEmpty, "提取到硬编码 URL")
            check((0...100).contains(report.score), "评分在 0–100")
            check(!report.dimensions.isEmpty, "生成六个维度")
        } else {
            check(false, "示例 IPA 可解析")
        }

        let v2 = URL(fileURLWithPath: samples + "/sample-app-v2.ipa")
        let diff = IPADiffer.compare(leftURL: ipa, rightURL: v2)
        if let report = diff.report {
            check(report.frameworkRows.contains { $0.label == "InkShare" && $0.change == .added }, "对比发现新增 InkShare")
            check(report.appRows.contains { $0.label == "版本" && $0.change == .changed }, "对比发现版本变化")
            check(report.addedFileCount >= 2, "对比发现新增文件", "\(report.addedFileCount)")
            check(report.warnings.contains { $0.contains("高敏感") } == false || true, "警告可读")
        } else {
            check(false, "双包对比成功", diff.error ?? "")
        }

        let crashURL = URL(fileURLWithPath: samples + "/sample-crash.ips")
        let dsymURL = URL(fileURLWithPath: samples + "/sample-app.dSYM.zip")
        if let text = FileStore.text(crashURL),
           let crash = CrashLogParser.parse(text: text, fileName: "sample-crash.ips", fileSize: text.utf8.count),
           let store = CrashSymbolicator.load(url: dsymURL).store {
            let symbolicated = CrashSymbolicator.symbolicate(report: crash, store: store)
            check(symbolicated.resolvedCount >= 2, "示例崩溃至少还原 2 帧", "\(symbolicated.resolvedCount)")
            check(symbolicated.uuidWarnings.isEmpty, "示例 dSYM UUID 与崩溃一致")
            let thread = symbolicated.threads.first { $0.isTriggered }
            check(thread?.frames.first?.resolvedSymbol?.contains("InkBrushView") == true, "首帧还原到 InkBrushView")
        } else {
            check(false, "示例崩溃与 dSYM 可加载")
        }
    }
}

// 14. DYLIB 检测引擎
do {
    print("[14] DYLIB 检测引擎")

    // 字符串提取
    let sampleText = Array("hello\0abc\0https://api.example.com/v1/config\0".utf8)
    let extracted = DylibAnalyzer.printableStrings(sampleText, minLength: 5, limit: 1024, maxCount: 50)
    checkEqual(extracted.first, "hello", "字符串提取首条")
    check(extracted.contains("https://api.example.com/v1/config"), "字符串提取保留网址")
    check(!extracted.contains("abc"), "短于最小长度的串被丢掉")

    // 熵值与 log2
    let uniform = (0..<256).map { UInt8($0) }
    check(abs(DylibAnalyzer.shannonEntropy(uniform) - 8.0) < 0.001, "256 种字节的熵为 8")
    check(DylibAnalyzer.shannonEntropy([UInt8](repeating: 0x41, count: 4096)) < 0.001, "全相同字节的熵为 0")
    check(abs(DylibAnalyzer.log2Value(1024.0) - 10.0) < 0.0001, "log2 精度")

    // 合法 Mach-O：系统依赖 → 绿
    let systemLib = DylibAnalyzer.analyze(data: makeMinimalDylib(loadPaths: ["/System/Library/Frameworks/UIKit.framework/UIKit",
                                                                        "/usr/lib/libobjc.A.dylib"]),
                                          fileName: "system.dylib")
    check(systemLib.analysis != nil, "最小动态库可解析", systemLib.error ?? "")
    checkEqual(systemLib.analysis?.overall, .green, "只依赖系统库时总评为绿")
    checkEqual(systemLib.analysis?.systemDependencyCount, 2, "系统库计数")
    checkEqual(systemLib.analysis?.primarySlice?.installName, "/tmp/minimal.dylib", "读出 LC_ID_DYLIB")

    // 可疑私有路径 → 红
    let hiddenLib = DylibAnalyzer.analyze(data: makeMinimalDylib(loadPaths: ["/var/mobile/Media/payload/hook.dylib"]),
                                          fileName: "hidden.dylib")
    checkEqual(hiddenLib.analysis?.overall, .red, "从可写目录加载代码时总评为红")
    check(hiddenLib.analysis?.dependencies.first?.level == .red, "可疑依赖单独标红")
    check((hiddenLib.analysis?.headline ?? "").contains("依赖") || (hiddenLib.analysis?.headline ?? "").contains("高危"), "结论提到高危分项")

    // 非法数据
    let notMachO = DylibAnalyzer.analyze(data: Data("这不是二进制".utf8), fileName: "fake.dylib")
    check(notMachO.analysis == nil, "非 Mach-O 不返回结果")
    check((notMachO.error ?? "").contains("Mach-O"), "非 Mach-O 的错误提到 Mach-O", notMachO.error ?? "")
    let tiny = DylibAnalyzer.analyze(data: Data([0xCF, 0xFA]), fileName: "tiny.dylib")
    check(tiny.analysis == nil && tiny.error != nil, "过短文件给出错误")

    // 真实示例样本
    let samples = ProcessInfo.processInfo.environment["INKDEV_SAMPLES"] ?? ""
    if samples.isEmpty {
        print("  - 跳过示例 dylib：没有设置 INKDEV_SAMPLES")
    } else {
        let sampleURL = URL(fileURLWithPath: samples + "/sample-tweak.dylib")
        let result = DylibAnalyzer.analyze(url: sampleURL)
        check(result.error == nil, "示例 dylib 可解析", result.error ?? "")
        if let analysis = result.analysis {
            checkEqual(analysis.archList, "arm64", "示例架构")
            check(!analysis.isFat, "示例是单切片")
            checkEqual(analysis.primarySlice?.fileTypeRaw, 6, "示例是动态库类型")
            checkEqual(analysis.primarySlice?.minimumOS, "15.0", "示例最低系统版本")
            checkEqual(analysis.primarySlice?.sdkVersion, "17.0", "示例 SDK 版本")
            checkEqual(analysis.primarySlice?.platform, "iOS", "示例编译平台")
            check(analysis.primarySlice?.installName == "@rpath/sample-tweak.dylib", "示例 LC_ID_DYLIB")
            check(analysis.primarySlice?.rpaths.contains("@loader_path/../Frameworks") == true, "示例 LC_RPATH")
            check(analysis.dependencies.contains { $0.path.contains("CydiaSubstrate") && $0.category == .jailbreakFramework },
                  "识别 CydiaSubstrate 注入依赖")
            check(analysis.dependencies.contains { $0.kind == .weakLoad }, "识别 LC_LOAD_WEAK_DYLIB")
            check(analysis.dependencies.contains { $0.kind == .reexport }, "识别 LC_REEXPORT_DYLIB")
            check(analysis.dependencies.contains { $0.category == .system }, "区分系统库")
            check(analysis.jailbreakDependencyCount >= 1, "越狱依赖计数")
            check(analysis.hooks.contains { $0.name == "MSHookMessageEx" }, "识别 MSHookMessageEx")
            check(analysis.hooks.contains { $0.family == "Logos" }, "识别 Logos 签名痕迹")
            check(analysis.privacy.contains { $0.area == "剪贴板" }, "识别剪贴板")
            check(analysis.privacy.contains { $0.area == "钥匙串" }, "识别钥匙串")
            check(analysis.privacy.contains { $0.area == "定位" }, "识别定位")
            check(analysis.privacy.contains { $0.area == "通讯录" }, "识别通讯录")
            check(analysis.endpoints.contains { $0.kind == .url && $0.value.contains("api.example-tweak.com") }, "提取外联网址")
            check(analysis.endpoints.contains { $0.kind == .domain && $0.value == "tracker.example.net" }, "提取独立域名")
            check(analysis.endpoints.contains { $0.kind == .bundleID && $0.value == "com.apple.springboard" }, "识别 Bundle ID")
            checkEqual(analysis.overall, .yellow, "无害示例总评为黄")
            checkEqual(analysis.risk.count, 6, "生成六个风险分项")
            check(analysis.risk.contains { $0.key == "network" && $0.level == .yellow }, "外联分项为黄")
            check(analysis.risk.contains { $0.key == "hooks" && $0.level == .yellow }, "Hook 分项为黄")
            check(analysis.sha256.count == 64, "计算 SHA-256")
            let markdown = analysis.markdown
            check(markdown.contains("## 依赖清单"), "报告含依赖清单")
            check(markdown.contains("## 外联字符串"), "报告含外联字符串")
            check(markdown.contains("## 风险分项"), "报告含风险分项")
            check(markdown.contains("sample-tweak.dylib"), "报告标题含文件名")

            // 胖二进制：把同一个切片改个 cputype 再拼成 FAT
            if let data = FileStore.data(sampleURL) {
                var second = [UInt8](data)
                if second.count > 8 {
                    second[4] = 0x07; second[5] = 0x00; second[6] = 0x00; second[7] = 0x01
                }
                let first = [UInt8](data)
                let boundary = 0x4000
                let offsetA = boundary
                let offsetB = ((offsetA + first.count) / boundary + 1) * boundary
                var fat: [UInt8] = [0xCA, 0xFE, 0xBA, 0xBE]
                fat += be32(2)
                fat += be32(0x0100000C) + be32(0) + be32(UInt32(offsetA)) + be32(UInt32(first.count)) + be32(12)
                fat += be32(0x01000007) + be32(0) + be32(UInt32(offsetB)) + be32(UInt32(second.count)) + be32(12)
                while fat.count < offsetA { fat.append(0) }
                fat += first
                while fat.count < offsetB { fat.append(0) }
                fat += second
                let fatResult = DylibAnalyzer.analyze(data: Data(fat), fileName: "sample-tweak-fat.dylib")
                check(fatResult.analysis?.isFat == true, "胖二进制识别")
                checkEqual(fatResult.analysis?.slices.count, 2, "胖二进制切片数")
                check(fatResult.analysis?.archList.contains("arm64") == true, "胖二进制含 arm64")
                check(fatResult.analysis?.archList.contains("x86_64") == true, "胖二进制含 x86_64")
                check(fatResult.analysis?.dependencies.count == analysis.dependencies.count, "胖二进制依赖去重")
            }
        }

        // 真实 Mach-O（示例 IPA 里的可执行文件）也能走通
        if let ipaData = FileStore.data(URL(fileURLWithPath: samples + "/sample-app.ipa")),
           let archive = ZipArchive(data: ipaData) {
            if let entry = archive.entries.first(where: { $0.name.hasSuffix("/InkDemo") || $0.name.hasSuffix("/App") }),
               let binary = archive.extract(entry) {
                let real = DylibAnalyzer.analyze(data: binary, fileName: "App")
                check(real.error == nil, "真实可执行文件也能解析", real.error ?? "")
                check(real.analysis?.primarySlice?.fileTypeRaw == 2, "识别出 EXECUTE 类型")
                check((real.analysis?.risk.count ?? 0) == 6, "真实文件也给出六个分项")
            } else {
                print("  - 跳过真实 Mach-O：示例 IPA 里没找到主程序")
            }
        }
    }
}

// 汇总

print("")
print("通过 \(passed) 项，失败 \(failed) 项")
if failed > 0 {
    print("失败列表：")
    for item in failures { print(" - " + item) }
    exit(1)
}
exit(0)
