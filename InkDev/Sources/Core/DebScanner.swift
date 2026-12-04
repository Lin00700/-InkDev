import Foundation

// MARK: - 风险等级

enum DebRiskLevel: String, Comparable {
    case green
    case yellow
    case red

    var severity: Int {
        switch self {
        case .green: return 0
        case .yellow: return 1
        case .red: return 2
        }
    }

    var title: String {
        switch self {
        case .green: return "绿"
        case .yellow: return "黄"
        case .red: return "红"
        }
    }

    var plainTitle: String {
        switch self {
        case .green: return "看着正常"
        case .yellow: return "需要留意"
        case .red: return "高危信号"
        }
    }

    static func < (lhs: DebRiskLevel, rhs: DebRiskLevel) -> Bool {
        lhs.severity < rhs.severity
    }

    static func worst(_ levels: [DebRiskLevel]) -> DebRiskLevel {
        levels.max() ?? .green
    }
}

// MARK: - control 元数据

struct DebControl {
    let fields: [(key: String, value: String)]

    func value(_ key: String) -> String? {
        fields.first(where: { $0.key.lowercased() == key.lowercased() })?.value
    }

    var package: String { value("Package") ?? "—" }
    var name: String { value("Name") ?? "" }
    var version: String { value("Version") ?? "—" }
    var architecture: String { value("Architecture") ?? "—" }
    var author: String { value("Author") ?? value("Maintainer") ?? "—" }
    var maintainer: String { value("Maintainer") ?? "—" }
    var depends: String { value("Depends") ?? "" }
    var description: String { value("Description") ?? "" }
    var section: String { value("Section") ?? "—" }
    var homepage: String { value("Homepage") ?? "" }
    var installedSize: String { value("Installed-Size") ?? "" }

    var displayName: String {
        name.isEmpty ? package : name
    }

    /// 把 control 原文按 RFC822 规则读成有序字段（续行用空格开头）
    static func parse(text: String) -> DebControl {
        var fields: [(key: String, value: String)] = []
        for rawLine in text.components(separatedBy: "\n") {
            let line = rawLine.replacingOccurrences(of: "\r", with: "")
            if line.isEmpty { continue }
            if line.hasPrefix(" ") || line.hasPrefix("\t") {
                if let lastIndex = fields.indices.last {
                    let extra = line.trimmingCharacters(in: .whitespaces)
                    fields[lastIndex].value += (fields[lastIndex].value.isEmpty ? "" : "\n") + extra
                }
                continue
            }
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
            let value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            if key.isEmpty { continue }
            fields.append((key: key, value: value))
        }
        return DebControl(fields: fields)
    }
}

// MARK: - 安装脚本

struct DebScriptLine: Identifiable {
    let id = UUID()
    let number: Int
    let text: String
    let level: DebRiskLevel?
    let note: String?
}

struct DebScript: Identifiable {
    let id = UUID()
    let name: String
    let path: String
    let size: Int
    let lines: [DebScriptLine]
    let shebang: String?
    let note: String?

    var redCount: Int { lines.filter { $0.level == .red }.count }
    var yellowCount: Int { lines.filter { $0.level == .yellow }.count }
    var level: DebRiskLevel {
        if redCount > 0 { return .red }
        if yellowCount > 0 { return .yellow }
        return .green
    }
}

// MARK: - 注入过滤器

struct DebFilterReason {
    let title: String
    let detail: String
}

struct DebFilter: Identifiable {
    let id = UUID()
    let path: String
    let dylibName: String
    let bundles: [String]
    let executables: [String]
    let classes: [String]
    let hasFilterKey: Bool
    let parseNote: String?
    let level: DebRiskLevel
    let reasons: [DebFilterReason]
}

// MARK: - 动态库扫描

struct DebBinaryFlag: Identifiable {
    let id = UUID()
    let level: DebRiskLevel
    let title: String
    let evidence: String
    let note: String
}

struct DebBinaryScan: Identifiable {
    let id = UUID()
    let path: String
    let size: Int
    let architecture: String
    let fileType: String
    let minimumOS: String?
    let dependencies: [String]
    let rpaths: [String]
    let flags: [DebBinaryFlag]
    let isMachO: Bool
    let note: String?

    var level: DebRiskLevel {
        var levels = flags.map { $0.level }
        if !isMachO { levels.append(.yellow) }
        return DebRiskLevel.worst(levels)
    }

    var redCount: Int { flags.filter { $0.level == .red }.count }
    var yellowCount: Int { flags.filter { $0.level == .yellow }.count }
}

// MARK: - 文件落点

struct DebFileTarget: Identifiable {
    let id = UUID()
    let path: String
    let size: Int
    let kind: String
    let mode: String
    let level: DebRiskLevel?
    let note: String?

    var isSensitive: Bool { level != nil }
}

// MARK: - 结论条目

struct DebFinding: Identifiable {
    let id = UUID()
    let level: DebRiskLevel
    let category: String
    let title: String
    let detail: String
}

// MARK: - 架构判断

struct DebArchitectureInfo {
    let family: String
    let raw: String
    let level: DebRiskLevel?
    let detail: String
    let installNote: String

    var isKnown: Bool { family != "未知" }
}

// MARK: - 扫描结果

struct DebScanResult {
    let fileName: String
    let fileSize: Int
    let archive: DebArchive
    let control: DebControl
    let architecture: DebArchitectureInfo
    let scripts: [DebScript]
    let filters: [DebFilter]
    let binaries: [DebBinaryScan]
    let files: [DebFileTarget]
    let findings: [DebFinding]
    let rating: DebRiskLevel
    let summary: String
    let injectionTargets: [String]
    let hasInstallScripts: Bool

    var redCount: Int { findings.filter { $0.level == .red }.count }
    var yellowCount: Int { findings.filter { $0.level == .yellow }.count }
    var regularFileCount: Int { files.filter { $0.kind != "目录" }.count }

    var ratingHeadline: String {
        switch rating {
        case .red: return "建议先别装，至少把红色几条看完"
        case .yellow: return "可以装，但要清楚它在做什么"
        case .green: return "没发现明显的危险动作"
        }
    }
}

// MARK: - 扫描器

enum DebScanner {

    static func scan(url: URL) -> (result: DebScanResult?, error: String?) {
        guard let data = FileStore.data(url) else {
            return (nil, "读不到文件。可能它还在 iCloud 里没下载完，先到「文件」App 里点开一次。")
        }
        return scan(data: data, fileName: url.lastPathComponent)
    }

    static func scan(data: Data, fileName: String) -> (result: DebScanResult?, error: String?) {
        let parsed = DebArchive.parse(data: data)
        guard let archive = parsed.archive else {
            return (nil, parsed.error ?? "解析失败。")
        }

        let controlEntry = archive.controlEntries.first(where: {
            $0.path == "/control" || $0.path.hasSuffix("/control")
        })
        let controlText = controlEntry?.data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
        let control = DebControl.parse(text: controlText)

        var findings: [DebFinding] = []
        let architecture = architectureInfo(control: control, entries: archive.dataEntries)
        if let level = architecture.level {
            findings.append(DebFinding(level: level,
                                       category: "架构",
                                       title: "\(architecture.family) 架构提醒",
                                       detail: architecture.detail))
        }

        let scripts = scanScripts(archive.controlEntries)
        for script in scripts {
            for line in script.lines where line.level != nil {
                guard let level = line.level else { continue }
                findings.append(DebFinding(level: level,
                                           category: "安装脚本",
                                           title: "\(script.name) 第 \(line.number) 行：\(line.note ?? "可疑命令")",
                                           detail: line.text.trimmingCharacters(in: .whitespaces)))
            }
        }
        if !scripts.isEmpty {
            findings.append(DebFinding(level: .yellow,
                                       category: "安装脚本",
                                       title: "安装脚本以 root 身份运行",
                                       detail: "dpkg 执行的 preinst / postinst 等脚本拥有系统最高权限，能改任何文件、装守护进程。改包的人和你有一样的权力，所以要看清每一行。"))
        }

        let filters = scanFilters(archive.dataEntries)
        for filter in filters {
            for reason in filter.reasons {
                findings.append(DebFinding(level: filter.level,
                                           category: "注入范围",
                                           title: "\(filter.dylibName)：\(reason.title)",
                                           detail: reason.detail))
            }
        }

        let binaries = scanBinaries(archive.dataEntries)
        for binary in binaries {
            for flag in binary.flags where flag.level != .green {
                findings.append(DebFinding(level: flag.level,
                                           category: "动态库",
                                           title: "\(shortName(binary.path))：\(flag.title)",
                                           detail: flag.note + "\n证据：" + flag.evidence))
            }
        }

        let files = scanFiles(archive.dataEntries)
        for file in files where file.isSensitive {
            guard let level = file.level else { continue }
            findings.append(DebFinding(level: level,
                                       category: "文件落点",
                                       title: file.path,
                                       detail: file.note ?? "写入敏感位置。"))
        }

        // 没有 control 文件本身也值得提醒
        if controlText.isEmpty {
            findings.append(DebFinding(level: .yellow,
                                       category: "元数据",
                                       title: "读不到 control 文件",
                                       detail: "没有 control 就没有包名、版本和架构声明，只能靠文件列表判断，来源可信度要打折扣。"))
        }

        let rating = DebRiskLevel.worst(findings.map { $0.level })
        let summary = summaryText(rating: rating,
                                  red: findings.filter { $0.level == .red }.count,
                                  yellow: findings.filter { $0.level == .yellow }.count)

        var injectionTargets: [String] = []
        for filter in filters {
            for bundle in filter.bundles where !injectionTargets.contains(bundle) {
                injectionTargets.append(bundle)
            }
        }

        let result = DebScanResult(fileName: fileName,
                                   fileSize: data.count,
                                   archive: archive,
                                   control: control,
                                   architecture: architecture,
                                   scripts: scripts,
                                   filters: filters,
                                   binaries: binaries,
                                   files: files,
                                   findings: findings,
                                   rating: rating,
                                   summary: summary,
                                   injectionTargets: injectionTargets,
                                   hasInstallScripts: !scripts.isEmpty)
        return (result, nil)
    }

    // MARK: 架构

    static func architectureInfo(control: DebControl, entries: [DebTarEntry]) -> DebArchitectureInfo {
        let raw = control.architecture
        let lower = raw.lowercased()
        let family: String
        var detail: String
        var level: DebRiskLevel? = nil
        var installNote = ""

        switch lower {
        case "iphoneos-arm":
            family = "Rootful"
            detail = "这是旧式 rootful 包：文件直接写进系统根目录（/Library、/usr），只适合 checkra1n / unc0ver / Taurine 这类有完整根文件系统的越狱。"
            installNote = "手机上必须是 rootful 越狱；在 Dopamine 等 rootless 越狱上会装到错误位置或直接失败。"
        case "iphoneos-arm64":
            family = "Rootless"
            detail = "这是 rootless 包：所有文件都放在 /var/jb 这个「影子根目录」里，适配 Dopamine / palera1n rootless 等新越狱。"
            installNote = "手机上必须装了 rootless 越狱（/var/jb 存在）；rootful 设备装了会找不到文件。"
        case "iphoneos-arm64e":
            family = "Roothide"
            detail = "这是 roothide 包：给 RootHide 越狱用的 arm64e 变体，路径同样在 /var/jb 下，但钩子方式不同。"
            installNote = "需要 RootHide 越狱；普通 rootless 环境可能装不上或注入失败。"
        default:
            family = "未知"
            level = .yellow
            detail = "Architecture 写的是「\(raw)」，不是常见的 ios 越狱架构（iphoneos-arm / iphoneos-arm64 / iphoneos-arm64e），可能是别的平台或写错了。"
            installNote = "装之前确认它确实是给 iPhone 的包。"
        }

        // 路径与架构是否对得上
        let normalized = entries.map { $0.path }
        let rootlessPaths = normalized.filter { $0.hasPrefix("/var/jb/") }.count
        let rootPaths = normalized.filter { path in
            if path.hasPrefix("/var/jb/") { return false }
            let prefixes = ["/Library/", "/usr/", "/bin/", "/sbin/", "/System/", "/etc/", "/Applications/"]
            return prefixes.contains(where: { path.hasPrefix($0) })
        }.count

        if family == "Rootless" && rootPaths > 0 {
            level = .yellow
            detail += "\n但包里有 \(rootPaths) 个文件写在 /Library、/usr 等根目录，而不是 /var/jb：路径和架构声明混用了，在 rootless 越狱上可能装错位置。"
        } else if family == "Rootful" && rootlessPaths > 0 {
            level = .yellow
            detail += "\n但包里有 \(rootlessPaths) 个文件写在 /var/jb：这是 rootless 的路径，和 rootful 声明混用了，老越狱上装完可能不生效。"
        } else if rootlessPaths > 0 && rootPaths > 0 {
            level = .yellow
            detail += "\n包里同时有 /var/jb 和根目录两套路径，属于混装包，安装位置容易出错。"
        }

        return DebArchitectureInfo(family: family,
                                   raw: raw,
                                   level: level,
                                   detail: detail,
                                   installNote: installNote)
    }

    // MARK: 安装脚本

    private struct ScriptRule {
        let patterns: [String]
        let level: DebRiskLevel
        let title: String
        let note: String
    }

    private static let scriptRules: [ScriptRule] = [
        ScriptRule(patterns: ["rm -rf", "rm -fr", "rm -r -f", "rm -f -r"],
                   level: .red,
                   title: "递归强删",
                   note: "递归强删目录，一条命令就能清掉整个文件夹"),
        ScriptRule(patterns: ["curl ", "curl\t", "wget ", "wget\t"],
                   level: .red,
                   title: "联网下载",
                   note: "安装时从网上拉取内容，下载到的东西不受你控制"),
        ScriptRule(patterns: ["nc -", "nc\t", "netcat", "socat ", "ncat "],
                   level: .red,
                   title: "原始网络连接",
                   note: "打开原始网络连接，可用来传文件或做反弹 shell"),
        ScriptRule(patterns: ["bash -c", "sh -c", "eval ", "eval("],
                   level: .red,
                   title: "动态执行命令",
                   note: "把拼出来的字符串当命令执行，内容可以临时生成，很难预判"),
        ScriptRule(patterns: ["launchdaemons", "launchagents"],
                   level: .red,
                   title: "写常驻守护进程",
                   note: "往 LaunchDaemons / LaunchAgents 写开机自启项，装完会一直在后台跑"),
        ScriptRule(patterns: ["ssh ", "scp ", "sshpass"],
                   level: .red,
                   title: "远程登录/拷贝",
                   note: "用 ssh/scp 连别的机器，正常的插件安装不需要这个"),
        ScriptRule(patterns: ["chmod 777", "chmod -r 777", "chmod 0777", "chmod a+rwx"],
                   level: .yellow,
                   title: "权限全开",
                   note: "777 让任何人都能改、能执行，容易被别的程序替换"),
        ScriptRule(patterns: ["chown root", "chown -r root", "chown 0:0", "chown root:wheel"],
                   level: .yellow,
                   title: "改文件属主为 root",
                   note: "把文件交给 root 拥有，配合 setuid 可以提权"),
        ScriptRule(patterns: ["chmod +s", "chmod 4755", "chmod 6755", "setuid"],
                   level: .red,
                   title: "设置 setuid",
                   note: "让普通用户执行时拥有 root 权限，是最经典的提权后门手法"),
        ScriptRule(patterns: ["launchctl", "launchctl load", "launchctl bootstrap"],
                   level: .yellow,
                   title: "加载系统服务",
                   note: "让系统立即加载一个后台服务"),
        ScriptRule(patterns: ["killall", "sbreload", "respring", "uicache", "ldrestart"],
                   level: .yellow,
                   title: "重启桌面/刷新缓存",
                   note: "会让桌面重启或图标缓存刷新，属于正常操作，但脚本会短暂打断你"),
        ScriptRule(patterns: ["dpkg ", "apt ", "apt-get"],
                   level: .yellow,
                   title: "再装别的包",
                   note: "安装过程中还会装其他依赖包，实际装进来的东西不止这一个"),
        ScriptRule(patterns: ["defaults write", "plutil -replace", "plutil -insert"],
                   level: .yellow,
                   title: "改系统偏好设置",
                   note: "直接改系统设置项，装完可能改变你原有的行为"),
        ScriptRule(patterns: ["base64 -d", "base64 -D", "base64 --decode"],
                   level: .yellow,
                   title: "解码隐藏内容",
                   note: "把编码过的内容还原后执行，看不懂就别装"),
        ScriptRule(patterns: ["python", "perl ", "ruby "],
                   level: .yellow,
                   title: "调用脚本解释器",
                   note: "用解释器跑附加脚本，内容可能藏在别处"),
        ScriptRule(patterns: ["/etc/passwd", "/etc/master.passwd", "/etc/shadow"],
                   level: .red,
                   title: "碰系统账户文件",
                   note: "读取或改写账户密码文件，正常插件不需要"),
        ScriptRule(patterns: ["rm -f ", "rm -f\t"],
                   level: .yellow,
                   title: "删除文件",
                   note: "安装/卸载时删除文件，确认删的不是你的数据"),
        ScriptRule(patterns: ["ln -s", "ln -sf"],
                   level: .green,
                   title: "创建软链接",
                   note: "创建符号链接，常见的安装动作")
    ]

    static func scanScripts(_ entries: [DebTarEntry]) -> [DebScript] {
        let names = ["preinst", "postinst", "prerm", "postrm"]
        var scripts: [DebScript] = []
        for entry in entries {
            let base = entry.path.split(separator: "/").last.map(String.init) ?? ""
            guard names.contains(base) else { continue }
            guard let data = entry.data, let text = String(data: data, encoding: .utf8) else {
                scripts.append(DebScript(name: base,
                                         path: entry.path,
                                         size: entry.data?.count ?? entry.size,
                                         lines: [],
                                         shebang: nil,
                                         note: "读不出脚本文本（可能是二进制或编码不支持）。"))
                continue
            }
            var lines: [DebScriptLine] = []
            let rawLines = text.components(separatedBy: "\n")
            var shebang: String? = nil
            for (index, raw) in rawLines.enumerated() {
                let clean = raw.replacingOccurrences(of: "\r", with: "")
                if index == 0 && clean.hasPrefix("#!") {
                    shebang = clean
                }
                let trimmed = clean.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty { continue }
                if trimmed.hasPrefix("#") {
                    lines.append(DebScriptLine(number: index + 1, text: clean, level: nil, note: nil))
                    continue
                }
                let normalized = normalizeCommand(clean)
                var matchedLevel: DebRiskLevel? = nil
                var notes: [String] = []
                for rule in scriptRules {
                    if rule.patterns.contains(where: { normalized.contains($0) }) {
                        if rule.level > (matchedLevel ?? .green) || matchedLevel == nil {
                            matchedLevel = rule.level
                        }
                        if !notes.contains(rule.note) { notes.append(rule.note) }
                    }
                }
                lines.append(DebScriptLine(number: index + 1,
                                           text: clean,
                                           level: matchedLevel,
                                           note: notes.prefix(2).joined(separator: "；")))
            }
            let note: String? = shebang == nil ? "脚本没有 #!/bin/sh 开头，执行时可能报错或被用奇怪的方式解释。" : nil
            scripts.append(DebScript(name: base,
                                     path: entry.path,
                                     size: data.count,
                                     lines: lines,
                                     shebang: shebang,
                                     note: note))
        }
        // dpkg 的执行顺序：preinst → 解包 → postinst →（卸载时）prerm → postrm
        let order = ["preinst": 0, "postinst": 1, "prerm": 2, "postrm": 3]
        return scripts.sorted { (order[$0.name] ?? 9) < (order[$1.name] ?? 9) }
    }

    private static func normalizeCommand(_ line: String) -> String {
        var result = line.lowercased()
        while result.contains("  ") {
            result = result.replacingOccurrences(of: "  ", with: " ")
        }
        return result
    }

    // MARK: 注入过滤器

    private static let sensitiveBundles: [(key: String, label: String)] = [
        ("com.apple.springboard", "桌面 SpringBoard"),
        ("com.apple.uikit", "UIKit（所有用系统控件的 App）"),
        ("com.apple.passbook", "钱包"),
        ("com.apple.wallet", "钱包"),
        ("com.icbc", "工商银行"),
        ("com.cmbchina", "招商银行"),
        ("com.bankcomm", "交通银行"),
        ("com.chinamworld", "建设银行"),
        ("com.abchina", "农业银行"),
        ("com.bankofchina", "中国银行"),
        ("com.unionpay", "云闪付"),
        ("com.alipay", "支付宝"),
        ("com.eg.android.alipaygphone", "支付宝"),
        ("com.tencent.xin", "微信"),
        ("com.tencent.mqq", "QQ"),
        ("com.taobao", "淘宝"),
        ("com.paypal", "PayPal"),
        ("com.chase", "Chase 银行"),
        ("com.bankofamerica", "美国银行"),
        ("com.wellsfargo", "富国银行"),
        ("com.apple.mobilesafari", "Safari"),
        ("com.apple.mobilemail", "邮件"),
        ("com.apple.mobilesms", "信息"),
        ("com.apple.mobilephone", "电话")
    ]

    static func scanFilters(_ entries: [DebTarEntry]) -> [DebFilter] {
        var filters: [DebFilter] = []
        for entry in entries {
            let lower = entry.path.lowercased()
            guard lower.hasSuffix(".plist"),
                  lower.contains("dynamiclibraries") || lower.contains("tweakinject") || lower.contains("substrate") || lower.contains("ellekit") else {
                continue
            }
            guard let data = entry.data else { continue }
            var bundles: [String] = []
            var executables: [String] = []
            var classes: [String] = []
            var hasFilterKey = false
            var parseNote: String? = nil
            let object = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil))
            if let dict = object as? [String: Any] {
                if let filter = dict["Filter"] as? [String: Any] {
                    hasFilterKey = true
                    bundles = (filter["Bundles"] as? [String]) ?? []
                    executables = (filter["Executables"] as? [String]) ?? []
                    classes = (filter["Classes"] as? [String]) ?? []
                } else if dict["Filter"] != nil {
                    hasFilterKey = true
                    parseNote = "Filter 存在但结构不是字典，无法读取 Bundles / Executables。"
                }
            } else {
                // 二进制 plist 或结构异常，退回按文本找 Bundle ID
                if let text = String(data: data, encoding: .isoLatin1) {
                    let pattern = "com\\.[A-Za-z0-9_.\\-]+"
                    if let regex = try? NSRegularExpression(pattern: pattern) {
                        let range = NSRange(text.startIndex..<text.endIndex, in: text)
                        for match in regex.matches(in: text, range: range) {
                            if let r = Range(match.range, in: text) {
                                let value = String(text[r])
                                if !bundles.contains(value) { bundles.append(value) }
                            }
                        }
                    }
                }
                parseNote = "这个 plist 解析不了（可能被加密或以二进制形式存在），只能按文本猜出部分 Bundle ID。"
            }

            var reasons: [DebFilterReason] = []
            var level: DebRiskLevel = .green

            if !hasFilterKey {
                level = .red
                reasons.append(DebFilterReason(title: "没有写 Filter（相当于全局注入）",
                                               detail: "没有 Filter 段时，多数注入框架会把这个库加载到所有进程，影响面最大。"))
            } else if bundles.isEmpty && executables.isEmpty {
                level = .red
                reasons.append(DebFilterReason(title: "Filter 为空（相当于全局注入）",
                                               detail: "Filter 里没有 Bundles 也没有 Executables，等于对所有进程生效。"))
            }

            for bundle in bundles {
                let lowerBundle = bundle.lowercased()
                if lowerBundle == "com.apple.springboard" {
                    level = .red
                    reasons.append(DebFilterReason(title: "注入 SpringBoard 桌面",
                                                   detail: "会改主屏、状态栏、锁屏。SpringBoard 挂了会直接白苹果或进不了桌面，风险最大。"))
                } else if lowerBundle == "com.apple.uikit" {
                    level = .red
                    reasons.append(DebFilterReason(title: "注入 UIKit（全局）",
                                                   detail: "几乎每个 App 都会被挂钩，耗电高、冲突大，出问题时很难定位是哪个 App。"))
                } else if let hit = sensitiveBundles.first(where: { lowerBundle.hasPrefix($0.key) }) {
                    level = .red
                    reasons.append(DebFilterReason(title: "注入「\(hit.label)」",
                                                   detail: "\(bundle)：这是存有账号、支付或隐私的 App，插件能看到界面上的输入和内容。"))
                } else if lowerBundle.contains("bank") || lowerBundle.contains("wallet") || lowerBundle.contains("pay") {
                    level = max(level, .yellow)
                    reasons.append(DebFilterReason(title: "注入金融类 App",
                                                   detail: "\(bundle) 的名字像银行 / 钱包 / 支付类 App，请确认它为什么需要进去。"))
                }
            }
            for executable in executables {
                let lowerExec = executable.lowercased()
                if lowerExec.contains("springboard") || lowerExec == "*" {
                    level = .red
                    reasons.append(DebFilterReason(title: "Executables 含 SpringBoard / 通配符",
                                                   detail: "注入范围非常大，几乎是全局生效。"))
                }
            }

            let dylib = dictFileName(for: entry.path)
            filters.append(DebFilter(path: entry.path,
                                     dylibName: dylib,
                                     bundles: bundles,
                                     executables: executables,
                                     classes: classes,
                                     hasFilterKey: hasFilterKey,
                                     parseNote: parseNote,
                                     level: level,
                                     reasons: reasons))
        }
        return filters
    }

    private static func dictFileName(for plistPath: String) -> String {
        let base = plistPath.split(separator: "/").last.map(String.init) ?? plistPath
        return base.replacingOccurrences(of: ".plist", with: "")
    }

    // MARK: 动态库

    static func scanBinaries(_ entries: [DebTarEntry]) -> [DebBinaryScan] {
        var results: [DebBinaryScan] = []
        for entry in entries {
            let lower = entry.path.lowercased()
            let isDylib = lower.hasSuffix(".dylib")
            let maybeBinary = isDylib || (entry.data?.looksLikeMachO ?? false)
            guard maybeBinary, let data = entry.data else { continue }
            // 只扫 Mach-O 和明显是二进制的文件；脚本交给安装脚本区
            if !isDylib && !data.looksLikeMachO { continue }

            guard let machO = MachOParser.parse(data: data, fileName: entry.path) else {
                results.append(DebBinaryScan(path: entry.path,
                                             size: data.count,
                                             architecture: "—",
                                             fileType: "无法解析",
                                             minimumOS: nil,
                                             dependencies: [],
                                             rpaths: [],
                                             flags: [],
                                             isMachO: false,
                                             note: "这个 .dylib 不是标准的 Mach-O（可能被加密、被裁切，或者只是个空壳），无法读取依赖和行为。"))
                continue
            }
            let slice = machO.primary
            let strings = asciiStrings(data, minLength: 5, limit: 16 * 1024 * 1024)
            let flags = behaviorFlags(strings: strings)
            results.append(DebBinaryScan(path: entry.path,
                                         size: data.count,
                                         architecture: slice?.archName ?? "—",
                                         fileType: slice?.fileType ?? "—",
                                         minimumOS: slice?.minimumOS,
                                         dependencies: slice?.dylibs.map { $0.path } ?? [],
                                         rpaths: slice?.rpaths ?? [],
                                         flags: flags,
                                         isMachO: true,
                                         note: nil))
        }
        return results
    }

    private static func asciiStrings(_ data: Data, minLength: Int, limit: Int) -> [String] {
        var strings: [String] = []
        var current: [UInt8] = []
        let bytes = [UInt8](data.prefix(limit))
        for byte in bytes {
            if byte >= 32 && byte < 127 {
                current.append(byte)
            } else {
                if current.count >= minLength, let text = String(bytes: current, encoding: .utf8) {
                    strings.append(text)
                }
                current.removeAll(keepingCapacity: true)
            }
        }
        if current.count >= minLength, let text = String(bytes: current, encoding: .utf8) {
            strings.append(text)
        }
        return strings
    }

    private static func behaviorFlags(strings: [String]) -> [DebBinaryFlag] {
        var flags: [DebBinaryFlag] = []
        func contains(_ needle: String) -> String? {
            strings.first(where: { $0.contains(needle) })
        }
        func add(_ level: DebRiskLevel, _ title: String, _ evidence: String, _ note: String) {
            if flags.contains(where: { $0.title == title }) { return }
            flags.append(DebBinaryFlag(level: level, title: title, evidence: evidence, note: note))
        }

        if let hit = contains("SecItemCopyMatching") ?? contains("SecItemAdd") ?? contains("SecItemUpdate") ?? contains("kSecClass") {
            add(.yellow, "访问钥匙串", hit, "钥匙串里存着登录令牌、Wi-Fi 密码、部分 App 的密码。插件读它，就可能读到本不该给它的东西。")
        }
        if let hit = contains("UIPasteboard") {
            add(.yellow, "读写剪贴板", hit, "剪贴板里常有你刚复制的密码、验证码、网址；插件可以静默读取。")
        }
        if let hit = contains("posix_spawn") ?? contains("NSTask") ?? contains("execve") {
            add(.yellow, "启动其他程序", hit, "插件可以拉起别的可执行文件，配合下载来的内容就能做任意事。")
        }
        if let hit = contains("dlopen") ?? contains("dlsym") {
            add(.yellow, "运行时加载代码", hit, "可以在运行时加载未随包分发的库，实际执行的代码可能不在这个包里。")
        }
        if let hit = contains("/etc/passwd") ?? contains("/etc/master.passwd") ?? contains("/etc/shadow") {
            add(.red, "读取系统账户文件", hit, "系统账户/密码文件只在做提权或抓密码时才会被读到。")
        }
        if let hit = contains("PT_DENY_ATTACH") ?? contains("ptrace") {
            add(.yellow, "反调试", hit, "阻止调试器附加，常见于想藏行为的程序。")
        }
        if let hit = contains("MSHookFunction") ?? contains("MSHookMessageEx") ?? contains("libsubstrate") {
            add(.green, "Substrate 挂钩", hit, "使用越狱常见的钩子框架，属于插件的基本工作方式。")
        }
        if let hit = contains("rebind_symbols") ?? contains("fishhook") {
            add(.green, "fishhook 改符号", hit, "运行时替换系统函数指针，正规插件和恶意代码都可能用。")
        }

        // URL
        let urls = strings.filter { $0.contains("http://") || $0.contains("https://") }
            .filter { $0.count < 300 }
        if !urls.isEmpty {
            let sample = urls.prefix(3).joined(separator: "  ")
            add(.yellow, "内置网络地址", sample, "库里写死了网址，说明它可能联网上传或下载。越狱插件一般不需要联网，看到要问一句「传什么」。")
        }

        // 硬编码 IP
        let ipPattern = "\\b(?:(?:25[0-5]|2[0-4][0-9]|1?[0-9]{1,2})\\.){3}(?:25[0-5]|2[0-4][0-9]|1?[0-9]{1,2})\\b"
        if let regex = try? NSRegularExpression(pattern: ipPattern) {
            for text in strings {
                let range = NSRange(text.startIndex..<text.endIndex, in: text)
                if let match = regex.firstMatch(in: text, range: range), let r = Range(match.range, in: text) {
                    let ip = String(text[r])
                    add(.red, "硬编码 IP 地址", ip, "直接写 IP 而不是域名，常用来绕过域名封锁或隐藏服务器归属，是最值得警惕的信号之一。")
                    break
                }
            }
        }

        // 调用 shell
        if let hit = contains("/bin/sh") ?? contains("/bin/bash") {
            add(.yellow, "调用 shell", hit, "插件内部会执行 shell 命令，具体跑什么要看上下文。")
        }

        return flags
    }

    // MARK: 文件落点

    static func scanFiles(_ entries: [DebTarEntry]) -> [DebFileTarget] {
        var results: [DebFileTarget] = []
        for entry in entries {
            let path = entry.path
            if path == "/" { continue }
            let sensitivity = pathSensitivity(path)
            results.append(DebFileTarget(path: path,
                                         size: entry.size,
                                         kind: entry.kindTitle,
                                         mode: entry.permissionText,
                                         level: sensitivity.level,
                                         note: sensitivity.note))
        }
        return results
    }

    static func pathSensitivity(_ rawPath: String) -> (level: DebRiskLevel?, note: String?) {
        var path = rawPath
        let rootless = path.hasPrefix("/var/jb/")
        if rootless { path = String(path.dropFirst("/var/jb".count)) }

        if path.hasPrefix("/Library/LaunchDaemons/") {
            return (.red, "开机自启的常驻进程：一开机就以 root 跑，不打开 App 也在后台。")
        }
        if path.hasPrefix("/Library/LaunchAgents/") {
            return (.red, "登录后自动运行的后台项，同样常驻。")
        }
        if path.hasPrefix("/System/") {
            return (.red, "改动系统目录：系统更新后容易白苹果或功能异常。")
        }
        if path.hasPrefix("/usr/bin/") || path.hasPrefix("/usr/sbin/") || path.hasPrefix("/bin/") || path.hasPrefix("/sbin/") {
            return (.yellow, "往系统命令目录放可执行文件：任何程序都能调用它，也可能顶替系统命令。")
        }
        if path.hasPrefix("/etc/") {
            return (.yellow, "改系统配置文件，影响范围超出这个插件。")
        }
        if path.hasPrefix("/Library/MobileSubstrate/DynamicLibraries/") || path.hasPrefix("/usr/lib/TweakInject/") {
            let lower = path.lowercased()
            if lower.hasSuffix(".dylib") || lower.hasSuffix(".plist") {
                return (nil, "插件本体：Substrate / ElleKit 从这个目录加载它，属于正常安装位置。")
            }
            return (.yellow, "往注入目录里放了不是 dylib / plist 的文件，确认一下是什么。")
        }
        if path.hasPrefix("/Library/Frameworks/") {
            return (.yellow, "安装框架到系统目录，所有 App 都能链接它。")
        }
        if path.hasPrefix("/Applications/") {
            return (.yellow, "直接安装一个 App 到系统应用目录。")
        }
        if path.hasPrefix("/Library/PreferenceBundles/") || path.hasPrefix("/Library/PreferenceLoader/") {
            return (nil, "设置面板：在「设置」里加一页开关，属于常见做法。")
        }
        if path.hasPrefix("/var/mobile/") {
            return (nil, "用户数据目录：会读写你的个人文件。")
        }
        return (nil, nil)
    }

    // MARK: 汇总文案

    private static func summaryText(rating: DebRiskLevel, red: Int, yellow: Int) -> String {
        switch rating {
        case .red:
            return "有 \(red) 处高危信号。这个包会在安装时做危险动作（下载、强删、提权、常驻），或把钩子伸进桌面和金融类 App。不是一定有毒，但一旦有问题代价很大：先确认作者和来源，看不懂的红色条目就别装。"
        case .yellow:
            return "有 \(yellow) 处需要留意的行为，但没有典型恶意特征。能装，前提是你信得过来源，并且清楚它为什么要这些权限。"
        case .green:
            return "没发现明显危险动作：没有危险的安装脚本、没有全局注入、没有联网或锁 IP 的迹象。绿色不等于绝对安全，只说明这个包里没有常见的高危写法。"
        }
    }

    static func shortName(_ path: String) -> String {
        path.split(separator: "/").last.map(String.init) ?? path
    }
}
