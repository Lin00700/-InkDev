import Foundation

// MARK: - 签名资产

enum SigningAssetKind: String {
    case profile = "描述文件"
    case p12 = "P12 证书"
}

struct SigningAsset: Identifiable {
    let id = UUID()
    let kind: SigningAssetKind
    let fileName: String
    let displayName: String
    let teamName: String
    let applicationIdentifier: String
    let expiration: Date?
    let platforms: [String]
    let devices: [String]
    let deviceCount: Int
    let provisionsAllDevices: Bool
    let isWildcard: Bool
    let certificates: [X509Summary]
    let entitlements: [String: Any]
    let isSuccess: Bool
    let note: String
    let fileSize: Int

    var daysLeft: Int? {
        guard let expiration = expiration else { return nil }
        return Int(floor(expiration.timeIntervalSinceNow / 86400.0))
    }

    var isExpired: Bool {
        guard let expiration = expiration else { return false }
        return expiration < Date()
    }

    var expiryText: String {
        guard let expiration = expiration else { return "—" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy-MM-dd"
        let base = formatter.string(from: expiration)
        if isExpired { return base + "（已过期）" }
        if let days = daysLeft { return base + "（还剩 \(days) 天）" }
        return base
    }

    var primaryCertificate: X509Summary? { certificates.first }

    var bundleIdentifier: String {
        // application-identifier = TEAMID.com.example.app
        let parts = applicationIdentifier.components(separatedBy: ".")
        if parts.count > 2 { return parts.dropFirst().joined(separator: ".") }
        return applicationIdentifier
    }
}

struct SigningCompareRow: Identifiable {
    let id = UUID()
    let label: String
    let values: [String]
    let highlight: Bool
}

// MARK: - 签名中心

enum SigningCenter {

    // MARK: 导入

    static func asset(fromProfile url: URL) -> SigningAsset? {
        guard let data = FileStore.data(url),
              let profile = ProvisioningParser.parse(data: data, fileName: url.lastPathComponent) else {
            return nil
        }
        return SigningAsset(kind: .profile,
                            fileName: url.lastPathComponent,
                            displayName: profile.name,
                            teamName: profile.teamName,
                            applicationIdentifier: profile.appIdentifier,
                            expiration: profile.expirationDate,
                            platforms: profile.platforms,
                            devices: profile.devices,
                            deviceCount: profile.devices.count,
                            provisionsAllDevices: profile.provisionsAllDevices,
                            isWildcard: profile.isWildcard,
                            certificates: profile.certificates,
                            entitlements: profile.entitlements,
                            isSuccess: true,
                            note: profile.isXcodeManaged ? "Xcode 自动管理" : "",
                            fileSize: data.count)
    }

    static func asset(fromP12 url: URL, password: String) -> SigningAsset {
        let data = FileStore.data(url) ?? Data()
        let inspection = P12Inspector.inspect(data: data, password: password)
        let identity = inspection.identity
        return SigningAsset(kind: .p12,
                            fileName: url.lastPathComponent,
                            displayName: identity?.shortName ?? url.lastPathComponent,
                            teamName: identity?.issuer ?? "—",
                            applicationIdentifier: "（证书不含 App ID）",
                            expiration: identity?.notAfter ?? inspection.chain.first?.notAfter,
                            platforms: ["iOS"],
                            devices: [],
                            deviceCount: 0,
                            provisionsAllDevices: false,
                            isWildcard: false,
                            certificates: inspection.allCertificates,
                            entitlements: [:],
                            isSuccess: inspection.isSuccess,
                            note: inspection.statusMessage,
                            fileSize: data.count)
    }

    // MARK: 匹配与授权

    /// 描述文件的 App ID 是否覆盖这个 Bundle ID（支持通配符）
    static func matches(profileAppID: String, bundleID: String) -> Bool {
        var pattern = profileAppID.trimmingCharacters(in: .whitespaces)
        // 描述文件里的 application-identifier 通常带 Team ID 前缀（10 位大写字母/数字），比较时去掉
        let parts = pattern.components(separatedBy: ".")
        if parts.count > 2, parts[0].count >= 4, parts[0] == parts[0].uppercased(),
           parts[0].allSatisfy({ $0.isLetter || $0.isNumber }) {
            pattern = parts.dropFirst().joined(separator: ".")
        }
        if pattern == bundleID { return true }
        guard pattern.contains("*") else { return false }
        if pattern.hasSuffix("*") {
            let prefix = String(pattern.dropLast())
            return bundleID.hasPrefix(prefix)
        }
        // 形如 com.example.*.demo 的中间通配
        let wildcardParts = pattern.components(separatedBy: "*")
        if wildcardParts.count == 2 {
            return bundleID.hasPrefix(wildcardParts[0]) && bundleID.hasSuffix(wildcardParts[1])
        }
        return false
    }

    /// 设备 UDID 是否在描述文件里
    static func deviceAuthorized(profile: ProvisioningProfile, udid: String) -> Bool? {
        let trimmed = udid.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !trimmed.isEmpty else { return nil }
        if profile.provisionsAllDevices { return true }
        // 部分描述文件（App Store 类型）没有设备列表，此时不予判断
        if profile.devices.isEmpty { return nil }
        return profile.devices.contains { $0.uppercased() == trimmed }
    }

    // MARK: 对比

    static func compare(_ assets: [SigningAsset]) -> [SigningCompareRow] {
        guard !assets.isEmpty else { return [] }
        func row(_ label: String, _ values: [String], highlight: Bool = false) -> SigningCompareRow {
            return SigningCompareRow(label: label, values: values, highlight: highlight)
        }
        var rows: [SigningCompareRow] = []
        rows.append(row("类型", assets.map { $0.kind.rawValue }))
        rows.append(row("名称", assets.map { $0.displayName }))
        rows.append(row("团队 / 颁发者", assets.map { $0.teamName }))
        rows.append(row("App ID", assets.map { $0.applicationIdentifier }))
        rows.append(row("Bundle ID", assets.map { $0.bundleIdentifier }))
        rows.append(row("到期", assets.map { $0.expiryText },
                        highlight: assets.contains { $0.isExpired }))
        rows.append(row("平台", assets.map { $0.platforms.isEmpty ? "—" : $0.platforms.joined(separator: "/") }))
        rows.append(row("设备数", assets.map { $0.kind == .profile ? "\($0.deviceCount)" : "—" },
                        highlight: assets.contains { $0.kind == .profile
                            && $0.deviceCount == 0 && !$0.provisionsAllDevices }))
        rows.append(row("全设备", assets.map { $0.kind == .profile ? ($0.provisionsAllDevices ? "是" : "否") : "—" }))
        rows.append(row("通配符", assets.map { $0.kind == .profile ? ($0.isWildcard ? "是" : "否") : "—" }))
        rows.append(row("证书数", assets.map { "\($0.certificates.count)" }))
        let certNames = assets.map { asset -> String in
            if let cert = asset.primaryCertificate { return cert.shortName }
            return "—"
        }
        rows.append(row("主证书", certNames,
                        highlight: Set(certNames).count == certNames.count && certNames.count > 1))
        return rows
    }

    /// 给单个资产列出需要处理的问题
    static func warnings(for asset: SigningAsset) -> [String] {
        var list: [String] = []
        if !asset.isSuccess {
            list.append(asset.note.isEmpty ? "解析失败：确认文件完整、密码正确。" : asset.note)
        }
        if asset.isExpired {
            list.append("已过期：过期描述文件签出的 App 无法启动，需要重新生成。")
        } else if let days = asset.daysLeft, days <= 30 {
            list.append("只剩 \(days) 天：建议现在就开始准备续签。")
        }
        if asset.kind == .profile {
            if asset.deviceCount == 0 && !asset.provisionsAllDevices {
                list.append("设备列表为空：可能是 App Store 类型描述文件，或文件被裁剪。")
            }
            if asset.isWildcard {
                list.append("通配符 App ID：不能用于推送、App 组、关联域名等需要明确 Bundle ID 的能力。")
            }
            if let cert = asset.primaryCertificate, cert.isExpired {
                list.append("描述文件内嵌的证书已过期。")
            }
        }
        if asset.kind == .p12 {
            if asset.certificates.isEmpty {
                list.append("没有解析出证书链：确认密码正确，且导出时包含了证书。")
            }
            if let cert = asset.primaryCertificate, let days = cert.daysLeft, days <= 30 && !cert.isExpired {
                list.append("证书只剩 \(days) 天，不等于描述文件到期；续签时两者都要换。")
            }
        }
        return list
    }

    /// 描述文件与 Bundle ID 的核对（给单包页面用）
    static func bundleCheck(profile: ProvisioningProfile?, bundleID: String) -> (ok: Bool, text: String) {
        guard let profile = profile else {
            return (false, "没有描述文件可核对。")
        }
        if matches(profileAppID: profile.appIdentifier, bundleID: bundleID) {
            if profile.isWildcard {
                return (true, "描述文件 App ID「\(profile.appIdentifier)」是通配符，覆盖 \(bundleID)。")
            }
            return (true, "描述文件 App ID 与 \(bundleID) 完全匹配。")
        }
        return (false, "描述文件 App ID「\(profile.appIdentifier)」不覆盖 \(bundleID)，装上去会启动失败。")
    }
}
