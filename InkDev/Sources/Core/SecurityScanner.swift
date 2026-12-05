import Foundation

// MARK: - 严重度与证据

enum SecuritySeverity: Int, Comparable, CaseIterable {
    case info = 0
    case low = 1
    case medium = 2
    case high = 3

    var title: String {
        switch self {
        case .info: return "提示"
        case .low: return "低"
        case .medium: return "中"
        case .high: return "高"
        }
    }

    var plainTitle: String {
        switch self {
        case .info: return "仅供参考"
        case .low: return "轻微"
        case .medium: return "值得注意"
        case .high: return "需要核实"
        }
    }

    static func < (lhs: SecuritySeverity, rhs: SecuritySeverity) -> Bool {
        return lhs.rawValue < rhs.rawValue
    }

    static func worst(_ list: [SecuritySeverity]) -> SecuritySeverity {
        return list.max() ?? .info
    }
}

struct SecurityEvidence: Identifiable, Hashable {
    let id = UUID()
    let location: String      // 出现在哪个二进制 / 哪个框架
    let snippet: String       // 命中的原始字符串
    let note: String          // 上下文说明
}

struct SecurityFinding: Identifiable {
    let id = UUID()
    let category: String          // 维度：敏感能力 / 网络外联 / …
    let title: String
    let severity: SecuritySeverity
    let confidence: Int           // 0–100，证据充分度，不是「恶意概率」
    let summary: String
    let advice: String
    let evidences: [SecurityEvidence]
}

struct SecurityDimensionScore: Identifiable {
    let id = UUID()
    let name: String
    let icon: String
    let score: Int          // 0–100，越高越需要关注
    let level: SecuritySeverity
    let detail: String
}

struct SecurityReport {
    let fileName: String
    let generatedAt: Date
    let score: Int                 // 100 = 没发现值得关注的东西
    let grade: String              // A / B / C / D
    let headline: String
    let findings: [SecurityFinding]
    let urls: [String]
    let domains: [String]
    let ipAddresses: [String]
    let scannedBinaries: Int
    let totalStrings: Int
    let dimensions: [SecurityDimensionScore]
    let entitlementsReviewed: Int
    let notes: [String]

    var highCount: Int { findings.filter { $0.severity == .high }.count }
    var mediumCount: Int { findings.filter { $0.severity == .medium }.count }

    var sortedFindings: [SecurityFinding] {
        return findings.sorted { left, right in
            if left.severity != right.severity { return left.severity > right.severity }
            return left.confidence > right.confidence
        }
    }

    /// 给报告中心 / 分享用的中文 Markdown
    func markdown() -> String {
        var lines: [String] = []
        lines.append("# IPA 深度安全扫描 · \(fileName)")
        lines.append("")
        lines.append("- 生成时间：\(Humanize.date(generatedAt))")
        lines.append("- 综合评分：\(score) / 100（\(grade) 级）")
        lines.append("- 扫描二进制：\(scannedBinaries) 个，提取字符串：\(totalStrings) 条")
        lines.append("- 权限条目：\(entitlementsReviewed) 条")
        lines.append("- 高关注：\(highCount) 条 · 中关注：\(mediumCount) 条")
        lines.append("")
        lines.append("> 说明：以下结论来自静态证据与上下文分级，表示「值得核实的地方」，不等于判定 App 恶意。置信度只反映证据是否充分。")
        lines.append("")
        if !dimensions.isEmpty {
            lines.append("## 维度概览")
            for dimension in dimensions {
                lines.append("- \(dimension.name)：\(dimension.score)/100 · \(dimension.level.plainTitle) —— \(dimension.detail)")
            }
            lines.append("")
        }
        lines.append("## 发现")
        if sortedFindings.isEmpty {
            lines.append("没有发现需要特别核实的证据。")
        }
        for (index, finding) in sortedFindings.enumerated() {
            lines.append("")
            lines.append("### \(index + 1). [\(finding.severity.title)] \(finding.title)")
            lines.append("- 维度：\(finding.category) · 置信度 \(finding.confidence)%")
            lines.append("- 说明：\(finding.summary)")
            lines.append("- 建议：\(finding.advice)")
            for evidence in finding.evidences.prefix(6) {
                lines.append("  - 证据（\(evidence.location)）：`\(evidence.snippet)` —— \(evidence.note)")
            }
        }
        if !urls.isEmpty || !ipAddresses.isEmpty {
            lines.append("")
            lines.append("## 硬编码地址")
            for url in urls.prefix(40) { lines.append("- URL：\(url)") }
            for ip in ipAddresses.prefix(20) { lines.append("- IP：\(ip)") }
        }
        if !notes.isEmpty {
            lines.append("")
            lines.append("## 扫描备注")
            for note in notes { lines.append("- \(note)") }
        }
        return lines.joined(separator: "\n")
    }
}

// MARK: - 规则

private struct SecurityRule {
    let id: String
    let category: String
    let severity: SecuritySeverity
    let title: String
    let detail: String
    let advice: String
    let patterns: [String]
    /// 命中后给「敏感能力」维度加的权重
    let dimensionWeight: Int
}

enum SecurityScanner {

    // MARK: 规则表

    private static let rules: [SecurityRule] = [
        // 敏感能力
        SecurityRule(id: "keychain", category: "敏感能力", severity: .info,
                     title: "使用钥匙串（Keychain）",
                     detail: "能读写系统钥匙串里的密码与令牌。正常登录、保存账号也会用到。",
                     advice: "结合硬编码服务器与网络能力一起看：只有「读取 + 外发」同时出现才需要警惕。",
                     patterns: ["SecItemAdd", "SecItemCopyMatching", "SecItemUpdate", "kSecClassGenericPassword"],
                     dimensionWeight: 8),
        SecurityRule(id: "pasteboard", category: "敏感能力", severity: .low,
                     title: "访问系统剪贴板",
                     detail: "可以读取或写入剪贴板；剪贴板里常有刚复制的验证码、密码、链接。",
                     advice: "确认它是否在启动或后台静默读取剪贴板；iOS 14+ 会在顶部显示读取提示。",
                     patterns: ["UIPasteboard", "generalPasteboard", "pasteboardWithName"],
                     dimensionWeight: 16),
        SecurityRule(id: "camera", category: "敏感能力", severity: .low,
                     title: "相机 / 麦克风",
                     detail: "调用摄像头或麦克风采集。",
                     advice: "核对 Info.plist 的用途说明是否与 App 功能一致；权限弹窗由系统把关。",
                     patterns: ["AVCaptureDevice", "AVCaptureSession", "AVAudioRecorder", "requestAccess(for:"],
                     dimensionWeight: 14),
        SecurityRule(id: "location", category: "敏感能力", severity: .low,
                     title: "定位能力",
                     detail: "请求定位，可能包含后台定位。",
                     advice: "检查是否声明了 requestAlwaysAuthorization 与 UIBackgroundModes=location。",
                     patterns: ["CLLocationManager", "requestAlwaysAuthorization", "startMonitoringSignificantLocationChanges"],
                     dimensionWeight: 14),
        SecurityRule(id: "contacts", category: "敏感能力", severity: .low,
                     title: "通讯录 / 照片 / 日历",
                     detail: "读取用户个人数据（联系人、相册、日历）。",
                     advice: "确认读取范围与用途；越权批量读取通讯录是常见的数据收集行为。",
                     patterns: ["CNContactStore", "PHPhotoLibrary", "EKEventStore", "ABAddressBook"],
                     dimensionWeight: 12),
        SecurityRule(id: "deviceid", category: "敏感能力", severity: .low,
                     title: "设备标识采集",
                     detail: "读取设备标识或广告标识。",
                     advice: "IDFA 需要 ATT 授权；IDFV 只在本厂 App 内唯一。",
                     patterns: ["identifierForVendor", "advertisingIdentifier", "ASIdentifierManager"],
                     dimensionWeight: 8),

        // 反调试 / 注入 / 越狱
        SecurityRule(id: "antidebug", category: "反调试与注入", severity: .medium,
                     title: "反调试痕迹",
                     detail: "出现 ptrace / PT_DENY_ATTACH / sysctl 等常见反调试调用。加固过的 App 会主动阻止调试器附加。",
                     advice: "单独出现通常是加固或防逆向；与动态注入库同时出现时才需要重点核实。",
                     patterns: ["PT_DENY_ATTACH", "ptrace", "sysctl", "getppid", "_dyld_image_count"],
                     dimensionWeight: 26),
        SecurityRule(id: "injection", category: "反调试与注入", severity: .high,
                     title: "动态注入框架痕迹",
                     detail: "出现 Substrate / Frida / fishhook 等 hook 框架的符号或路径，意味着运行时可被改写。",
                     advice: "这类库能拦截任意方法调用；若不是你自己的调试版本，应视为高风险。",
                     patterns: ["CydiaSubstrate", "MSHookFunction", "MSHookMessageEx", "fishhook", "rebind_symbols",
                                "FridaGadget", "frida_agent", "libhooker", "SubstrateLoader", "libcycript"],
                     dimensionWeight: 55),
        SecurityRule(id: "jailbreak", category: "反调试与注入", severity: .medium,
                     title: "越狱环境探测",
                     detail: "检查 Cydia / /bin/bash / sshd 等越狱特征。",
                     advice: "探测本身常见于安全类 App；结合文件写入与提权行为判断。",
                     patterns: ["/Applications/Cydia.app", "/bin/bash", "/usr/sbin/sshd", "cydia://", "jailbreak"],
                     dimensionWeight: 18),

        // 高危调用
        SecurityRule(id: "privateapi", category: "私有 API", severity: .high,
                     title: "疑似私有 API",
                     detail: "调用 Apple 未公开的接口（SpringBoard、应用管理、状态栏等）。",
                     advice: "私有 API 会被 App Store 拒绝，也是插件/外挂的典型特征；自签工具类需确认来源。",
                     patterns: ["_LSApplicationWorkspace", "SBSLaunchApplicationWithIdentifier", "UIStatusBar",
                                "SBSCreatePort", "MobileInstallation", "NSClassFromString(\"UIStatusBar"],
                     dimensionWeight: 45),
        SecurityRule(id: "runtime", category: "私有 API", severity: .low,
                     title: "运行时动态调用",
                     detail: "使用 dlopen / dlsym / objc_msgSend 动态查找并调用方法，静态分析难以看清真实意图。",
                     advice: "很多框架与 SDK 都会用；结合字符串里出现的敏感类名一起判断。",
                     patterns: ["dlsym", "dlopen", "objc_msgSend", "NSSelectorFromString", "performSelector"],
                     dimensionWeight: 10),
        SecurityRule(id: "shell", category: "私有 API", severity: .high,
                     title: "执行系统命令",
                     detail: "出现 system / popen / fork / execve 等进程调用；沙盒正常情况下几乎用不到。",
                     advice: "自签环境下这类调用可能被用于提权或安装其它组件，需逐条核实。",
                     patterns: ["system(", "popen(", "fork(", "execve(", "posix_spawn"],
                     dimensionWeight: 40),
        SecurityRule(id: "filewrite", category: "隐私数据", severity: .medium,
                     title: "越界文件访问",
                     detail: "访问沙盒外的系统路径（/var、/private、/Library/MobileSubstrate 等）。",
                     advice: "正常 App 只能写自己的容器；访问系统目录通常意味着越狱环境或私有能力。",
                     patterns: ["/var/mobile", "/private/var", "/Library/MobileSubstrate", "/etc/hosts", "/var/jb/"],
                     dimensionWeight: 30),

        // 网络外联
        SecurityRule(id: "http", category: "网络外联", severity: .info,
                     title: "具备网络请求能力",
                     detail: "使用系统网络请求与 Socket 接口。",
                     advice: "联网本身不是问题；把它与下方硬编码地址对照，确认数据去向。",
                     patterns: ["NSURL" + "Session", "URL" + "Session", "CF" + "Stream", "socket(", "connect(", "getaddrinfo"],
                     dimensionWeight: 10),
        SecurityRule(id: "cleartext", category: "网络外联", severity: .medium,
                     title: "明文 HTTP 地址",
                     detail: "硬编码了 http:// 地址，流量可被中间人读取或篡改。",
                     advice: "确认是否为内网调试地址；正式服务应使用 HTTPS 并在 ATS 中收紧例外。",
                     patterns: ["http://"],
                     dimensionWeight: 22),
        SecurityRule(id: "analytics", category: "网络外联", severity: .info,
                     title: "统计 / 推送 SDK",
                     detail: "集成了第三方统计或推送组件。",
                     advice: "这类 SDK 会收集设备与行为数据；可在隐私清单里核对收集范围。",
                     patterns: ["umeng", "UMeng", "Bugly", "FirebaseAnalytics", "GrowingIO", "SensorsAnalytics", "JPush"],
                     dimensionWeight: 6)
    ]

    // MARK: 入口

    /// 对已经解析好的 IPA 做深度安全扫描。全部在本机完成，不联网。
    static func scan(analysis: IPAAnalysis, archive: ZipArchive) -> SecurityReport {
        var notes: [String] = []
        var corpus: [(location: String, strings: [String])] = []

        // 1. 收集二进制字符串：主 App + 扩展 + 体积较大的框架，最多 8 个，单文件最多 48 MB
        var binariesScanned = 0
        var stringBudget = 400_000
        let candidates = analysis.binaries.sorted { $0.size > $1.size }.prefix(8)
        for binary in candidates {
            guard binariesScanned < 8, stringBudget > 0 else { break }
            guard let entry = archive.entry(named: binary.path),
                  let data = archive.extract(entry) else { continue }
            let limited = data.count > 48 * 1024 * 1024 ? Data(data.prefix(48 * 1024 * 1024)) : data
            let extracted = extractStrings(from: limited, minimumLength: 5, limit: min(80_000, stringBudget))
            stringBudget -= extracted.count
            if !extracted.isEmpty {
                corpus.append((location: shortLocation(binary.path), strings: extracted))
            }
            binariesScanned += 1
        }

        // 2. 主二进制若没在 binaries 里（极少见），从 Payload 里再捞一次
        if corpus.isEmpty,
           let firstBinary = archive.entries.first(where: { $0.name.hasPrefix("Payload/") && $0.name.contains(".app/") && !$0.name.hasSuffix("/") && $0.compressionMethod == 0 }) {
            if let data = archive.extract(firstBinary) {
                let extracted = extractStrings(from: Data(data.prefix(48 * 1024 * 1024)), minimumLength: 5, limit: 120_000)
                if !extracted.isEmpty {
                    corpus.append((location: shortLocation(firstBinary.name), strings: extracted))
                }
            }
        }

        let totalStrings = corpus.reduce(0) { $0 + $1.strings.count }

        // 3. 建立全局字符串索引（只保留第一次出现的位置，控制内存）
        var index: [String: (location: String, original: String)] = [:]
        index.reserveCapacity(min(totalStrings * 2, 400_000))
        for bucket in corpus {
            for string in bucket.strings {
                let key = string.lowercased()
                if index[key] == nil {
                    index[key] = (bucket.location, string)
                }
            }
        }

        // 4. 规则匹配
        var hits: [String: [(location: String, snippet: String)]] = [:]
        for (key, value) in index {
            for rule in rules {
                for pattern in rule.patterns {
                    if key.contains(pattern.lowercased()) {
                        var list = hits[rule.id] ?? []
                        if list.count < 12 {
                            list.append((value.location, trimmed(value.original, limit: 120)))
                        }
                        hits[rule.id] = list
                    }
                }
            }
        }

        var findings: [SecurityFinding] = []
        for rule in rules {
            guard let matches = hits[rule.id], !matches.isEmpty else { continue }
            let locations = Set(matches.map { $0.location })
            let inMain = locations.contains("主程序")
            let confidence = min(96, 42 + min(4, matches.count) * 12 + (inMain ? 12 : 0) + (locations.count > 1 ? 6 : 0))
            let contextNote: String
            if inMain && locations.count > 1 {
                contextNote = "同时出现在主程序与 \(locations.count - 1) 个内嵌组件中"
            } else if inMain {
                contextNote = "出现在主程序"
            } else {
                contextNote = "仅出现在内嵌组件（可能是第三方 SDK）"
            }
            let evidences = matches.prefix(6).map { item in
                SecurityEvidence(location: item.location,
                                 snippet: item.snippet,
                                 note: contextNote)
            }
            findings.append(SecurityFinding(category: rule.category,
                                            title: rule.title,
                                            severity: rule.severity,
                                            confidence: confidence,
                                            summary: rule.detail + "（\(contextNote)）",
                                            advice: rule.advice,
                                            evidences: Array(evidences)))
        }

        // 5. 硬编码地址与域名
        let addresses = extractAddresses(from: corpus)
        if !addresses.urls.isEmpty {
            let severities = addresses.cleartextCount > 0 ? SecuritySeverity.medium : .low
            findings.append(SecurityFinding(category: "网络外联",
                                            title: "硬编码服务器地址（\(addresses.urls.count) 条）",
                                            severity: severities,
                                            confidence: min(94, 55 + min(6, addresses.urls.count) * 6),
                                            summary: "包内字符串里直接写着服务器地址，可推断上报、更新或接口域名。明文地址 \(addresses.cleartextCount) 条。",
                                            advice: "逐条核对是否为你认识的域名；陌生域名 + 剪贴板/钥匙串访问同时出现时要格外谨慎。",
                                            evidences: addresses.urls.prefix(8).map {
                                                SecurityEvidence(location: "字符串常量", snippet: $0, note: "硬编码 URL")
                                            }))
        }
        if !addresses.ips.isEmpty {
            findings.append(SecurityFinding(category: "网络外联",
                                            title: "硬编码 IP 地址（\(addresses.ips.count) 个）",
                                            severity: .medium,
                                            confidence: min(92, 50 + min(6, addresses.ips.count) * 7),
                                            summary: "直接用 IP 连接会绕过域名风控，也常见于自建上报或代理。",
                                            advice: "确认这些 IP 属于你信任的服务；不认识的 IP 不要在这个 App 里输入敏感信息。",
                                            evidences: addresses.ips.prefix(6).map {
                                                SecurityEvidence(location: "字符串常量", snippet: $0, note: "硬编码 IP")
                                            }))
        }

        // 6. Entitlements 审计
        let entitlementFindings = auditEntitlements(analysis.entitlements)
        findings.append(contentsOf: entitlementFindings)

        // 7. 维度打分
        let dimensions = buildDimensions(findings: findings, hits: hits)

        // 8. 综合评分
        var penalty = 0
        for finding in findings {
            switch finding.severity {
            case .high: penalty += 18
            case .medium: penalty += 8
            case .low: penalty += 3
            case .info: penalty += 0
            }
        }
        var score = max(5, min(100, 100 - penalty))
        if corpus.isEmpty {
            score = min(score, 40)
            notes.append("没能从二进制里提取到字符串（可能被加密或裁剪），扫描结论仅供参考。")
        }
        if analysis.entitlements.isEmpty {
            notes.append("没有读到 Entitlements：这个包可能已被剥离签名，权限审计为空。")
        }
        if analysis.hasSCInfo {
            notes.append("包含 SC_Info：来自 App Store 的加密包，静态字符串可能不完整。")
        }
        let grade: String
        switch score {
        case 85...100: grade = "A"
        case 70..<85: grade = "B"
        case 50..<70: grade = "C"
        default: grade = "D"
        }

        let headline: String
        switch SecuritySeverity.worst(findings.map { $0.severity }) {
        case .high:
            headline = "有 \(findings.filter { $0.severity == .high }.count) 条高关注证据，建议逐条核实来源与用途。"
        case .medium:
            headline = "没有高危组合行为，但有 \(findings.filter { $0.severity == .medium }.count) 条中关注项值得看一眼。"
        case .low:
            headline = "只发现常见的敏感能力调用，没有明显的异常组合。"
        case .info:
            headline = "静态扫描没有发现值得停顿的证据。"
        }

        return SecurityReport(fileName: analysis.fileName,
                              generatedAt: Date(),
                              score: score,
                              grade: grade,
                              headline: headline,
                              findings: findings,
                              urls: addresses.urls,
                              domains: addresses.domains,
                              ipAddresses: addresses.ips,
                              scannedBinaries: binariesScanned,
                              totalStrings: totalStrings,
                              dimensions: dimensions,
                              entitlementsReviewed: analysis.entitlements.count,
                              notes: notes)
    }

    // MARK: 字符串提取

    /// 提取可打印 ASCII 串（长度 >= minimumLength）。Mach-O 的符号表、Objective-C 方法名、
    /// URL 常量都在这里，足以覆盖常见静态特征。
    static func extractStrings(from data: Data, minimumLength: Int, limit: Int) -> [String] {
        var results: [String] = []
        results.reserveCapacity(min(limit, 20_000))
        var current: [UInt8] = []
        current.reserveCapacity(64)
        let bytes = [UInt8](data)
        for byte in bytes {
            if byte >= 0x20 && byte <= 0x7E {
                current.append(byte)
                if current.count >= 512 {
                    if let text = String(bytes: current, encoding: .utf8) {
                        results.append(text)
                    }
                    current.removeAll(keepingCapacity: true)
                }
            } else {
                if current.count >= minimumLength, let text = String(bytes: current, encoding: .utf8) {
                    results.append(text)
                    if results.count >= limit { return results }
                }
                current.removeAll(keepingCapacity: true)
                if results.count >= limit { return results }
            }
        }
        if current.count >= minimumLength, let text = String(bytes: current, encoding: .utf8), results.count < limit {
            results.append(text)
        }
        return results
    }

    // MARK: 地址提取

    private static let benignDomainFragments: [String] = [
        "apple.com", "icloud.com", "mzstatic.com", "w3.org", "xml.org", "adobe.com",
        "schemas.android.com", "googleapis.com", "gstatic.com", "apple.co"
    ]

    struct AddressExtraction {
        var urls: [String] = []
        var domains: [String] = []
        var ips: [String] = []
        var cleartextCount: Int = 0
    }

    static func extractAddresses(from corpus: [(location: String, strings: [String])]) -> AddressExtraction {
        var result = AddressExtraction()
        var urlSet = Set<String>()
        var domainSet = Set<String>()
        var ipSet = Set<String>()

        let urlPattern = try? NSRegularExpression(pattern: "https?://[A-Za-z0-9._~:/?#\\[\\]@!$&'()*+,;=%-]{3,200}", options: [])
        let ipPattern = try? NSRegularExpression(pattern: "\\b(?:(?:25[0-5]|2[0-4]\\d|1\\d\\d|[1-9]?\\d)\\.){3}(?:25[0-5]|2[0-4]\\d|1\\d\\d|[1-9]?\\d)\\b", options: [])
        let domainPattern = try? NSRegularExpression(pattern: "\\b(?:[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?\\.)+(?:com|cn|net|org|io|co|xyz|top|info|me|tv|cc|app|dev|cloud|site|shop|vip|club|live|link|pro|tech|store|fun|online|work|hk|tw|jp|us|uk|de)\\b", options: [])

        for bucket in corpus {
            for string in bucket.strings {
                let lower = string.lowercased()
                let maybeURL = lower.contains("http")
                let maybeIP = string.contains(".") && string.contains(where: { $0.isNumber })
                let range = NSRange(string.startIndex..<string.endIndex, in: string)
                if maybeURL, let regex = urlPattern {
                    regex.enumerateMatches(in: string, options: [], range: range) { match, _, _ in
                        guard let match = match, let r = Range(match.range, in: string) else { return }
                        let url = String(string[r])
                        guard !benignDomainFragments.contains(where: { url.lowercased().contains($0) }) else { return }
                        if urlSet.insert(url).inserted {
                            result.urls.append(url)
                            if url.hasPrefix("http://") { result.cleartextCount += 1 }
                        }
                    }
                }
                if maybeIP, let regex = ipPattern {
                    regex.enumerateMatches(in: string, options: [], range: range) { match, _, _ in
                        guard let match = match, let r = Range(match.range, in: string) else { return }
                        let ip = String(string[r])
                        guard !ip.hasPrefix("0."), !ip.hasPrefix("127."), !ip.hasPrefix("255."), ip != "0.0.0.0" else { return }
                        if ipSet.insert(ip).inserted { result.ips.append(ip) }
                    }
                }
                if maybeIP, let regex = domainPattern, string.count <= 200 {
                    regex.enumerateMatches(in: string, options: [], range: range) { match, _, _ in
                        guard let match = match, let r = Range(match.range, in: string) else { return }
                        let domain = String(string[r]).lowercased()
                        guard !benignDomainFragments.contains(where: { domain.hasSuffix($0) }) else { return }
                        guard domain.contains("."), !domain.hasSuffix(".framework"), !domain.hasSuffix(".bundle") else { return }
                        if domainSet.insert(domain).inserted { result.domains.append(domain) }
                    }
                }
            }
        }

        if result.urls.count > 60 { result.urls = Array(result.urls.prefix(60)) }
        if result.domains.count > 60 { result.domains = Array(result.domains.prefix(60)) }
        if result.ips.count > 40 { result.ips = Array(result.ips.prefix(40)) }
        return result
    }

    // MARK: 权限审计

    static func auditEntitlements(_ entitlements: [String: Any]) -> [SecurityFinding] {
        var findings: [SecurityFinding] = []
        func evidence(_ key: String, _ value: Any) -> SecurityEvidence {
            return SecurityEvidence(location: "代码签名 Entitlements",
                                    snippet: "\(key) = \(stringValue(value))",
                                    note: "来自主二进制或内嵌描述文件")
        }

        if let debug = entitlements["get-task-allow"] as? Bool, debug {
            findings.append(SecurityFinding(category: "权限异常",
                                            title: "get-task-allow = true（可被调试）",
                                            severity: .medium,
                                            confidence: 96,
                                            summary: "这个包允许调试器附加，通常是开发签名遗留。任何人拿到都能读取运行时内存。",
                                            advice: "正式分发包应为 false；自签安装后也建议用未开启调试的证书重签。",
                                            evidences: [evidence("get-task-allow", debug)]))
        }
        let privateKeys = entitlements.keys.filter { $0.contains("com.apple.private") || $0.contains("com.apple.security.exception") }.sorted()
        if !privateKeys.isEmpty {
            findings.append(SecurityFinding(category: "权限异常",
                                            title: "包含私有权限声明（\(privateKeys.count) 条）",
                                            severity: .high,
                                            confidence: 92,
                                            summary: "出现 com.apple.private.* 权限，只有 Apple 特批或越狱环境才会生效；普通自签会直接启动失败。",
                                            advice: "核对它是否真的是系统级工具；普通 App 不应带这些权限。",
                                            evidences: privateKeys.prefix(6).map { evidence($0, entitlements[$0] ?? "") }))
        }
        if let platformApp = entitlements["platform-application"] as? Bool, platformApp {
            findings.append(SecurityFinding(category: "权限异常",
                                            title: "platform-application（平台应用权限）",
                                            severity: .high,
                                            confidence: 94,
                                            summary: "声明自己像系统应用一样运行，可绕过部分沙盒限制。",
                                            advice: "只有系统组件或越狱插件需要；普通 App 带上它极其异常。",
                                            evidences: [evidence("platform-application", platformApp)]))
        }
        if let disableValidation = entitlements["com.apple.security.cs.disable-library-validation"] as? Bool, disableValidation {
            findings.append(SecurityFinding(category: "权限异常",
                                            title: "关闭动态库校验",
                                            severity: .medium,
                                            confidence: 90,
                                            summary: "允许加载非同一签名的动态库，是注入与插件化的前提。",
                                            advice: "确认是否确实需要加载第三方 dylib；App Store 包不应包含。",
                                            evidences: [evidence("com.apple.security.cs.disable-library-validation", disableValidation)]))
        }
        for key in ["dynamic-codesigning", "run-unsigned-code", "com.apple.private.cs.debugger"] {
            if let value = entitlements[key] as? Bool, value {
                findings.append(SecurityFinding(category: "权限异常",
                                                title: "高危权限：\(key)",
                                                severity: .high,
                                                confidence: 93,
                                                summary: "允许运行时生成或执行未签名代码，等同于绕过系统代码完整性检查。",
                                                advice: "常规 App 完全不需要；出现即说明它具备自修改或注入能力。",
                                                evidences: [evidence(key, value)]))
            }
        }
        return findings
    }

    // MARK: 维度

    private static func buildDimensions(findings: [SecurityFinding],
                                        hits: [String: [(location: String, snippet: String)]]) -> [SecurityDimensionScore] {
        let definitions: [(String, String, [String])] = [
            ("敏感能力", "hand.raised", ["敏感能力"]),
            ("网络外联", "network", ["网络外联"]),
            ("反调试与注入", "ant", ["反调试与注入"]),
            ("私有 API 与提权", "exclamationmark.shield", ["私有 API"]),
            ("隐私数据", "doc.text.magnifyingglass", ["隐私数据"]),
            ("权限异常", "checkmark.seal", ["权限异常"])
        ]
        var result: [SecurityDimensionScore] = []
        for (name, icon, categories) in definitions {
            let related = findings.filter { categories.contains($0.category) }
            var score = 0
            for finding in related {
                switch finding.severity {
                case .high: score += 45
                case .medium: score += 20
                case .low: score += 8
                case .info: score += 2
                }
            }
            score = min(100, score)
            let level: SecuritySeverity
            switch score {
            case 60...: level = .high
            case 30..<60: level = .medium
            case 10..<30: level = .low
            default: level = .info
            }
            let detail: String
            if related.isEmpty {
                detail = "没有命中证据"
            } else {
                let titles = related.prefix(3).map { $0.title }.joined(separator: "、")
                detail = titles + (related.count > 3 ? " 等 \(related.count) 项" : "")
            }
            result.append(SecurityDimensionScore(name: name, icon: icon, score: score, level: level, detail: detail))
        }
        return result
    }

    // MARK: 工具

    private static func stringValue(_ value: Any) -> String {
        if let bool = value as? Bool { return bool ? "true" : "false" }
        if let string = value as? String { return string }
        if let array = value as? [Any] { return array.map { String(describing: $0) }.joined(separator: ", ") }
        return String(describing: value)
    }

    private static func trimmed(_ text: String, limit: Int) -> String {
        if text.count <= limit { return text }
        return String(text.prefix(limit)) + "…"
    }

    private static func shortLocation(_ path: String) -> String {
        if path.contains(".appex/") { return "扩展 " + (path.components(separatedBy: "/").last ?? path) }
        if path.contains(".framework/") {
            let parts = path.components(separatedBy: "/")
            if let framework = parts.first(where: { $0.hasSuffix(".framework") }) {
                return "框架 " + framework.replacingOccurrences(of: ".framework", with: "")
            }
        }
        if path.contains(".dylib") { return "库 " + (path.components(separatedBy: "/").last ?? path) }
        return "主程序"
    }
}
