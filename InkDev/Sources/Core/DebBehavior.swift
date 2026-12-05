import Foundation

// MARK: - 六维行为矩阵

struct DebBehaviorEvidence: Identifiable {
    let id = UUID()
    let source: String      // 脚本名 / 文件路径 / 动态库
    let text: String
    let strength: Int       // 1 间接，2 明确，3 直接执行
}

struct DebBehaviorDimension: Identifiable {
    let id = UUID()
    let key: String
    let name: String
    let icon: String
    let level: DebRiskLevel
    let confidence: Int     // 0–100
    let summary: String
    let evidences: [DebBehaviorEvidence]
}

struct DebBehaviorMatrix {
    let dimensions: [DebBehaviorDimension]
    let overall: DebRiskLevel

    var headline: String {
        let red = dimensions.filter { $0.level == .red }.count
        let yellow = dimensions.filter { $0.level == .yellow }.count
        if red > 0 { return "\(red) 个维度命中直接证据，安装前请逐条核对。" }
        if yellow > 0 { return "\(yellow) 个维度有间接迹象，多数插件正常行为也会命中。" }
        return "六个维度都没有发现明显的行为证据。"
    }
}

// MARK: - 构建器

enum DebBehaviorAnalyzer {

    private struct Rule {
        let dimension: String
        let keywords: [String]
        let strength: Int
        let note: String
        let isDirect: Bool
    }

    private static let dimensionOrder: [(key: String, name: String, icon: String)] = [
        ("system", "系统文件修改", "doc.badge.gearshape"),
        ("network", "网络下载", "arrow.down.circle"),
        ("launch", "开机自启 LaunchDaemons", "power"),
        ("springboard", "SpringBoard 操作", "rectangle.on.rectangle"),
        ("dylib", "可疑动态库", "shippingbox"),
        ("privacy", "剪贴板与敏感数据", "hand.raised")
    ]

    private static let rules: [Rule] = [
        Rule(dimension: "system", keywords: ["/System/", "/usr/libexec", "/bin/", "chmod", "chown", "mv ", "cp ", "rm -rf", "dpkg -i"], strength: 2,
             note: "直接改写系统目录，或调用提权/替换命令", isDirect: true),
        Rule(dimension: "system", keywords: ["/Library/", "/var/mobile", "/private/"], strength: 1,
             note: "写入系统级目录（rootful 插件的正常落点）", isDirect: false),
        Rule(dimension: "network", keywords: ["curl ", "wget ", "http://", "https://", "nc ", "ncat", "scp ", "ssh "], strength: 2,
             note: "安装期从网络下载或外传内容", isDirect: true),
        Rule(dimension: "network", keywords: ["Host:", "User-Agent", "api.", "/download"], strength: 1,
             note: "脚本里出现接口地址或下载路径", isDirect: false),
        Rule(dimension: "launch", keywords: ["/Library/LaunchDaemons", "/Library/LaunchAgents", "launchctl", "LaunchDaemons", "LaunchAgents"], strength: 3,
             note: "写入开机自启项并加载守护进程", isDirect: true),
        Rule(dimension: "launch", keywords: ["daemon", "keepalive", "runatload"], strength: 1,
             note: "出现守护进程/常驻相关字样", isDirect: false),
        Rule(dimension: "springboard", keywords: ["SpringBoard", "com.apple.springboard", "killall SpringBoard", "sbreload", "respring", "sbsettings"], strength: 3,
             note: "注入或重启桌面进程", isDirect: true),
        Rule(dimension: "springboard", keywords: ["MobileSafety", "WinterBoard", "SnowBoard", "themes"], strength: 1,
             note: "涉及桌面主题/美化", isDirect: false),
        Rule(dimension: "dylib", keywords: ["Substrate", "MSHookFunction", "MSHookMessageEx", "fishhook", "Frida", "libhooker", "CydiaSubstrate", "TweakInject"], strength: 3,
             note: "包含 hook 框架或注入器", isDirect: true),
        Rule(dimension: "dylib", keywords: [".dylib", ".plist", "Filter", "Bundles", "Executables"], strength: 1,
             note: "包含动态库与注入过滤配置", isDirect: false),
        Rule(dimension: "privacy", keywords: ["UIPasteboard", "pasteboard", "clipboard", "keychain", "Keychain", "SecItem", "contacts", "CNContact", "photo", "PhotoLibrary", "location", "CLLocation"], strength: 2,
             note: "访问剪贴板、钥匙串、通讯录、相册或定位", isDirect: true),
        Rule(dimension: "privacy", keywords: ["password", "token", "cookie", "Authorization", "Bearer", "sms", "验证码"], strength: 1,
             note: "出现凭据/验证码相关字样", isDirect: false),
        Rule(dimension: "privacy", keywords: ["com.apple.mobilesafari", "com.apple.mobilemail", "com.apple.MobileSMS", "com.apple.Preferences"], strength: 1,
             note: "把系统 App 当作注入目标", isDirect: false)
    ]

    static func analyze(_ result: DebScanResult) -> DebBehaviorMatrix {
        var buckets: [String: (level: DebRiskLevel, evidences: [DebBehaviorEvidence], directCount: Int)] = [:]

        // 1. 安装脚本逐行
        for script in result.scripts {
            for line in script.lines {
                let text = line.text
                let lower = text.lowercased()
                for rule in rules {
                    for keyword in rule.keywords {
                        if lower.contains(keyword.lowercased()) {
                            let evidence = DebBehaviorEvidence(source: "\(script.name):\(line.number)",
                                                               text: trimmed(text),
                                                               strength: rule.strength)
                            append(evidence, rule: rule, buckets: &buckets)
                            break
                        }
                    }
                }
            }
        }

        // 2. 文件落点
        for file in result.files {
            let text = file.path
            let lower = text.lowercased()
            for rule in rules {
                for keyword in rule.keywords {
                    if lower.contains(keyword.lowercased()) {
                        let evidence = DebBehaviorEvidence(source: file.path,
                                                           text: file.note ?? file.kind,
                                                           strength: rule.strength)
                        append(evidence, rule: rule, buckets: &buckets)
                        break
                    }
                }
            }
        }

        // 3. 动态库
        for binary in result.binaries {
            for flag in binary.flags {
                let text = flag.title + " " + flag.evidence
                let lower = text.lowercased()
                for rule in rules {
                    for keyword in rule.keywords {
                        if lower.contains(keyword.lowercased()) {
                            let evidence = DebBehaviorEvidence(source: binary.path,
                                                               text: flag.title + "：" + flag.evidence,
                                                               strength: max(2, rule.strength))
                            append(evidence, rule: rule, buckets: &buckets)
                            break
                        }
                    }
                }
            }
        }

        // 4. 注入过滤配置
        for filter in result.filters {
            let text = filter.dylibName + " " + filter.bundles.joined(separator: " ")
            let lower = text.lowercased()
            for rule in rules {
                for keyword in rule.keywords {
                    if lower.contains(keyword.lowercased()) {
                        let evidence = DebBehaviorEvidence(source: filter.path,
                                                           text: filter.dylibName + " → " + filter.bundles.joined(separator: ", "),
                                                           strength: rule.strength)
                        append(evidence, rule: rule, buckets: &buckets)
                        break
                    }
                }
            }
        }

        var dimensions: [DebBehaviorDimension] = []
        for definition in dimensionOrder {
            let bucket = buckets[definition.key] ?? (level: DebRiskLevel.green, evidences: [], directCount: 0)
            let uniqueEvidence = dedupe(bucket.evidences)
            let confidence = confidenceScore(evidences: uniqueEvidence, directCount: bucket.directCount)
            let level: DebRiskLevel
            if bucket.directCount >= 3 || (bucket.directCount >= 1 && uniqueEvidence.count >= 4) {
                level = .red
            } else if bucket.directCount >= 1 || uniqueEvidence.count >= 2 {
                level = .yellow
            } else {
                level = .green
            }
            let summary: String
            if uniqueEvidence.isEmpty {
                summary = "没有命中证据。"
            } else {
                let notes = Set(uniqueEvidence.prefix(3).map { $0.text })
                summary = "\(uniqueEvidence.count) 条证据：" + notes.joined(separator: "；")
            }
            dimensions.append(DebBehaviorDimension(key: definition.key,
                                                   name: definition.name,
                                                   icon: definition.icon,
                                                   level: level,
                                                   confidence: confidence,
                                                   summary: summary,
                                                   evidences: Array(uniqueEvidence.prefix(12))))
        }

        let overall = DebRiskLevel.worst(dimensions.map { $0.level })
        return DebBehaviorMatrix(dimensions: dimensions, overall: overall)
    }

    // MARK: 工具

    private static func append(_ evidence: DebBehaviorEvidence,
                               rule: Rule,
                               buckets: inout [String: (level: DebRiskLevel, evidences: [DebBehaviorEvidence], directCount: Int)]) {
        var bucket = buckets[rule.dimension] ?? (level: DebRiskLevel.green, evidences: [], directCount: 0)
        bucket.evidences.append(evidence)
        if rule.isDirect { bucket.directCount += 1 }
        buckets[rule.dimension] = bucket
    }

    private static func dedupe(_ list: [DebBehaviorEvidence]) -> [DebBehaviorEvidence] {
        var seen = Set<String>()
        var result: [DebBehaviorEvidence] = []
        for item in list {
            let key = item.source + "|" + item.text
            if seen.insert(key).inserted {
                result.append(item)
            }
        }
        return result.sorted { $0.strength > $1.strength }
    }

    private static func confidenceScore(evidences: [DebBehaviorEvidence], directCount: Int) -> Int {
        guard !evidences.isEmpty else { return 0 }
        let base = 35
        let diversity = min(30, Set(evidences.map { $0.source }).count * 8)
        let strength = min(30, directCount * 10)
        return min(97, base + diversity + strength)
    }

    private static func trimmed(_ text: String) -> String {
        let value = text.trimmingCharacters(in: .whitespaces)
        if value.count <= 160 { return value }
        return String(value.prefix(160)) + "…"
    }

    /// 给报告中心用的 Markdown
    static func markdown(matrix: DebBehaviorMatrix, result: DebScanResult) -> String {
        var lines: [String] = []
        lines.append("# DEB 行为分析 · \(result.control.package)")
        lines.append("")
        lines.append("- 版本：\(result.control.version) · 架构：\(result.architecture.family)")
        lines.append("- 文件：\(result.fileName)（\(Humanize.bytes(Int64(result.fileSize)))）")
        lines.append("- 六维总评：\(matrix.overall.plainTitle) —— \(matrix.headline)")
        lines.append("")
        for dimension in matrix.dimensions {
            lines.append("## \(dimension.name)（\(dimension.level.plainTitle) · 置信度 \(dimension.confidence)%）")
            lines.append(dimension.summary)
            if !dimension.evidences.isEmpty {
                for evidence in dimension.evidences.prefix(8) {
                    lines.append("- `\(evidence.source)`：\(evidence.text)")
                }
            }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }
}
