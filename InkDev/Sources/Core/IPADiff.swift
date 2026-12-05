import Foundation

// MARK: - 对比模型

enum DiffChange: String {
    case same = "相同"
    case added = "新增"
    case removed = "移除"
    case changed = "变化"
}

struct IPADiffRow: Identifiable {
    let id = UUID()
    let label: String
    let left: String
    let right: String
    let change: DiffChange
}

struct IPADiffFileRow: Identifiable {
    let id = UUID()
    let path: String
    let leftSize: Int?
    let rightSize: Int?
    let change: DiffChange
}

struct IPADiffReport {
    let leftName: String
    let rightName: String
    let leftVersion: String
    let rightVersion: String
    let leftSize: Int
    let rightSize: Int
    let appRows: [IPADiffRow]
    let frameworkRows: [IPADiffRow]
    let entitlementRows: [IPADiffRow]
    var signatureRows: [IPADiffRow]
    let binaryRows: [IPADiffRow]
    let fileRows: [IPADiffFileRow]
    let addedFileCount: Int
    let removedFileCount: Int
    let changedFileCount: Int
    let fileSizeDelta: Int
    let warnings: [String]

    var sizeDelta: Int { rightSize - leftSize }

    var markdown: String {
        var lines: [String] = []
        lines.append("# IPA 双包对比")
        lines.append("")
        lines.append("- 左：\(leftName)（v\(leftVersion)，\(Humanize.byteString(UInt64(leftSize)))）")
        lines.append("- 右：\(rightName)（v\(rightVersion)，\(Humanize.byteString(UInt64(rightSize)))）")
        lines.append("- 包体积变化：\(sizeDelta >= 0 ? "+" : "")\(Humanize.bytes(Int64(sizeDelta)))")
        lines.append("- 文件：新增 \(addedFileCount) · 移除 \(removedFileCount) · 变化 \(changedFileCount)")
        lines.append("")
        if !warnings.isEmpty {
            lines.append("## 需要注意")
            for warning in warnings { lines.append("- " + warning) }
            lines.append("")
        }
        appendSection(&lines, title: "基本信息", rows: appRows)
        appendSection(&lines, title: "Framework 增减", rows: frameworkRows)
        appendSection(&lines, title: "权限变化", rows: entitlementRows)
        appendSection(&lines, title: "签名与二进制", rows: signatureRows)
        appendSection(&lines, title: "体积与架构", rows: binaryRows)
        if !fileRows.isEmpty {
            lines.append("## 文件差异（前 \(min(fileRows.count, 80)) 条）")
            for row in fileRows.prefix(80) {
                let left = row.leftSize.map { Humanize.byteString(UInt64($0)) } ?? "—"
                let right = row.rightSize.map { Humanize.byteString(UInt64($0)) } ?? "—"
                lines.append("- [\(row.change.rawValue)] \(row.path)　\(left) → \(right)")
            }
        }
        return lines.joined(separator: "\n")
    }

    private func appendSection(_ lines: inout [String], title: String, rows: [IPADiffRow]) {
        guard !rows.isEmpty else { return }
        lines.append("")
        lines.append("## \(title)")
        for row in rows {
            lines.append("- [\(row.change.rawValue)] \(row.label)：\(row.left) → \(row.right)")
        }
    }
}

// MARK: - 对比器

enum IPADiffer {

    static func compare(leftURL: URL, rightURL: URL) -> (report: IPADiffReport?, error: String?) {
        let leftResult = IPAAnalyzer.analyze(url: leftURL)
        guard let left = leftResult.analysis else {
            return (nil, "左边这个包解析失败：" + (leftResult.error ?? "未知原因"))
        }
        let rightResult = IPAAnalyzer.analyze(url: rightURL)
        guard let right = rightResult.analysis else {
            return (nil, "右边这个包解析失败：" + (rightResult.error ?? "未知原因"))
        }
        let leftFiles = fileMap(url: leftURL)
        let rightFiles = fileMap(url: rightURL)
        var report = compare(left: left, right: right, leftFiles: leftFiles, rightFiles: rightFiles)

        // 6. 内嵌描述文件里的签名证书对比（需要原始包，纯数据对比不做这一项）
        if let leftSigning = signingMaterial(url: leftURL), let rightSigning = signingMaterial(url: rightURL) {
            report.signatureRows.append(row("签名证书", leftSigning.certName, rightSigning.certName))
            report.signatureRows.append(IPADiffRow(label: "证书 SHA-1",
                                                   left: leftSigning.certFingerprint,
                                                   right: rightSigning.certFingerprint,
                                                   change: leftSigning.certFingerprint == rightSigning.certFingerprint ? .same : .changed))
            report.signatureRows.append(IPADiffRow(label: "证书到期",
                                                   left: leftSigning.certExpiry,
                                                   right: rightSigning.certExpiry,
                                                   change: leftSigning.certExpiry == rightSigning.certExpiry ? .same : .changed))
        }
        return (report, nil)
    }

    struct SigningMaterial {
        let profileName: String
        let certName: String
        let certFingerprint: String
        let certExpiry: String
    }

    /// 从 IPA 内嵌描述文件里取签名证书信息（离线）
    static func signingMaterial(url: URL) -> SigningMaterial? {
        guard let data = FileStore.data(url), let archive = ZipArchive(data: data) else { return nil }
        let entry = archive.entries.first { $0.name.hasPrefix("Payload/") && $0.name.hasSuffix(".app/embedded.mobileprovision") }
        guard let entry = entry, let profileData = archive.extract(entry),
              let profile = ProvisioningParser.parse(data: profileData, fileName: "embedded.mobileprovision") else { return nil }
        guard let cert = profile.certificates.first else {
            return SigningMaterial(profileName: profile.name, certName: "描述文件内没有证书",
                                   certFingerprint: "—", certExpiry: "—")
        }
        let expiry: String
        if let date = cert.notAfter {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "zh_CN")
            formatter.dateFormat = "yyyy-MM-dd"
            expiry = formatter.string(from: date) + (cert.isExpired ? "（已过期）" : "")
        } else {
            expiry = "—"
        }
        return SigningMaterial(profileName: profile.name,
                               certName: cert.shortName,
                               certFingerprint: String(cert.sha1.prefix(20)),
                               certExpiry: expiry)
    }

    static func fileMap(url: URL) -> [String: Int] {
        guard let data = FileStore.data(url), let archive = ZipArchive(data: data) else { return [:] }
        var map: [String: Int] = [:]
        for entry in archive.entries where !entry.isDirectory {
            map[entry.name] = Int(entry.uncompressedSize)
        }
        return map
    }

    /// 纯数据对比：两个分析结果 + 两份「路径 → 解压后大小」表
    static func compare(left: IPAAnalysis,
                        right: IPAAnalysis,
                        leftFiles: [String: Int],
                        rightFiles: [String: Int]) -> IPADiffReport {
        var warnings: [String] = []

        // 1. 基本信息
        var appRows: [IPADiffRow] = []
        appRows.append(row("显示名", left.app.displayName, right.app.displayName))
        appRows.append(row("Bundle ID", left.app.bundleID, right.app.bundleID))
        appRows.append(row("版本", "\(left.app.shortVersion) (\(left.app.buildVersion))",
                           "\(right.app.shortVersion) (\(right.app.buildVersion))"))
        appRows.append(row("最低系统", left.app.minimumOS, right.app.minimumOS))
        appRows.append(row("支持设备", left.app.deviceFamilies.joined(separator: "/"),
                           right.app.deviceFamilies.joined(separator: "/")))
        appRows.append(row("URL Scheme", left.app.urlSchemes.joined(separator: ", "),
                           right.app.urlSchemes.joined(separator: ", ")))
        if left.app.bundleID != right.app.bundleID {
            warnings.append("Bundle ID 不同：它们在同一台手机上可以共存，但推送、钥匙串与 App 组不共享。")
        }
        if left.app.shortVersion == right.app.shortVersion && left.app.buildVersion == right.app.buildVersion {
            warnings.append("两个包的版本号完全相同：确认你比较的是不同构建，而不是同一份文件。")
        }

        // 2. Framework
        var frameworkRows: [IPADiffRow] = []
        let leftFrameworks = Set(left.frameworkNames)
        let rightFrameworks = Set(right.frameworkNames)
        for name in rightFrameworks.subtracting(leftFrameworks).sorted() {
            frameworkRows.append(IPADiffRow(label: name, left: "—", right: "有", change: .added))
        }
        for name in leftFrameworks.subtracting(rightFrameworks).sorted() {
            frameworkRows.append(IPADiffRow(label: name, left: "有", right: "—", change: .removed))
        }

        // 3. Entitlements
        var entitlementRows: [IPADiffRow] = []
        let leftKeys = Set(left.entitlements.keys)
        let rightKeys = Set(right.entitlements.keys)
        for key in rightKeys.subtracting(leftKeys).sorted() {
            entitlementRows.append(IPADiffRow(label: key, left: "—",
                                              right: valueText(right.entitlements[key]), change: .added))
        }
        if left.entitlements.isEmpty && !right.entitlements.isEmpty {
            warnings.append("左边没有读到 Entitlements（可能未签名），权限对比只能从「无」开始。")
        }
        for key in leftKeys.subtracting(rightKeys).sorted() {
            entitlementRows.append(IPADiffRow(label: key, left: valueText(left.entitlements[key]),
                                              right: "—", change: .removed))
        }
        for key in leftKeys.intersection(rightKeys).sorted() {
            let l = valueText(left.entitlements[key])
            let r = valueText(right.entitlements[key])
            if l != r {
                entitlementRows.append(IPADiffRow(label: key, left: l, right: r, change: .changed))
            }
        }
        let addedRisky = rightKeys.subtracting(leftKeys).filter { isRiskyEntitlement($0) }
        if !addedRisky.isEmpty {
            warnings.append("新增了 \(addedRisky.count) 个高敏感权限（如 \(addedRisky.prefix(2).joined(separator: "、"))），确认是有意为之。")
        }

        // 4. 签名
        var signatureRows: [IPADiffRow] = []
        signatureRows.append(row("内嵌描述文件",
                                 left.app.embeddedProfileName ?? "没有",
                                 right.app.embeddedProfileName ?? "没有"))
        signatureRows.append(row("描述文件剩余",
                                 profileDays(left.app), profileDays(right.app)))
        let leftSig = left.mainBinary?.machO?.primary?.codeSignatureSize ?? 0
        let rightSig = right.mainBinary?.machO?.primary?.codeSignatureSize ?? 0
        if leftSig != rightSig {
            signatureRows.append(IPADiffRow(label: "代码签名大小",
                                            left: Humanize.byteString(UInt64(leftSig)),
                                            right: Humanize.byteString(UInt64(rightSig)),
                                            change: .changed))
        }
        if left.hasSCInfo != right.hasSCInfo {
            signatureRows.append(IPADiffRow(label: "SC_Info",
                                            left: left.hasSCInfo ? "有" : "没有",
                                            right: right.hasSCInfo ? "有" : "没有",
                                            change: .changed))
        }

        // 5. 二进制 UUID / 加密
        var binaryRows: [IPADiffRow] = []
        let leftUUID = left.mainBinary?.machO?.primary?.uuid ?? "—"
        let rightUUID = right.mainBinary?.machO?.primary?.uuid ?? "—"
        binaryRows.append(IPADiffRow(label: "主二进制 UUID", left: leftUUID, right: rightUUID,
                                     change: leftUUID == rightUUID ? .same : .changed))
        let leftCrypt = left.mainBinary?.machO?.primary?.cryptid ?? 0
        let rightCrypt = right.mainBinary?.machO?.primary?.cryptid ?? 0
        binaryRows.append(IPADiffRow(label: "加密状态",
                                     left: leftCrypt == 0 ? "未加密" : "已加密（cryptid \(leftCrypt)）",
                                     right: rightCrypt == 0 ? "未加密" : "已加密（cryptid \(rightCrypt)）",
                                     change: leftCrypt == rightCrypt ? .same : .changed))
        let leftArch = left.mainBinary?.machO?.primary?.archName ?? "—"
        let rightArch = right.mainBinary?.machO?.primary?.archName ?? "—"
        binaryRows.append(IPADiffRow(label: "主二进制架构", left: leftArch, right: rightArch,
                                     change: leftArch == rightArch ? .same : .changed))
        binaryRows.append(IPADiffRow(label: "主二进制体积",
                                     left: Humanize.byteString(UInt64(left.mainBinary?.size ?? 0)),
                                     right: Humanize.byteString(UInt64(right.mainBinary?.size ?? 0)),
                                     change: (left.mainBinary?.size ?? 0) == (right.mainBinary?.size ?? 0) ? .same : .changed))
        if leftCrypt != 0 || rightCrypt != 0 {
            warnings.append("至少一侧是加密包（cryptid ≠ 0）：字符串与符号对比会缺失，体积差异也不代表真实代码变化。")
        }

        // 6. 文件
        var fileRows: [IPADiffFileRow] = []
        var added = 0, removed = 0, changedCount = 0
        let leftTotal = leftFiles.values.reduce(0, +)
        let rightTotal = rightFiles.values.reduce(0, +)
        for (path, size) in rightFiles.sorted(by: { $0.key < $1.key }) {
            if let old = leftFiles[path] {
                if old != size {
                    changedCount += 1
                    if fileRows.count < 400 {
                        fileRows.append(IPADiffFileRow(path: path, leftSize: old, rightSize: size, change: .changed))
                    }
                }
            } else {
                added += 1
                if fileRows.count < 400 {
                    fileRows.append(IPADiffFileRow(path: path, leftSize: nil, rightSize: size, change: .added))
                }
            }
        }
        for (path, size) in leftFiles.sorted(by: { $0.key < $1.key }) where rightFiles[path] == nil {
            removed += 1
            if fileRows.count < 400 {
                fileRows.append(IPADiffFileRow(path: path, leftSize: size, rightSize: nil, change: .removed))
            }
        }
        fileRows.sort { left, right in
            let order: [DiffChange: Int] = [.added: 0, .removed: 1, .changed: 2, .same: 3]
            let l = order[left.change] ?? 9
            let r = order[right.change] ?? 9
            if l != r { return l < r }
            return abs((left.rightSize ?? 0) - (left.leftSize ?? 0)) > abs((right.rightSize ?? 0) - (right.leftSize ?? 0))
        }

        if added > 0 && removed == 0 {
            warnings.append("只有新增文件、没有删除：常见于资源或 SDK 版本升级。")
        }
        let grew = rightTotal - leftTotal
        if abs(grew) > 20 * 1024 * 1024 {
            warnings.append("解压后体积变化 \(Humanize.bytes(Int64(grew)))，幅度较大，建议按体积排行核对新增资源。")
        }

        return IPADiffReport(leftName: left.fileName,
                             rightName: right.fileName,
                             leftVersion: "\(left.app.shortVersion) (\(left.app.buildVersion))",
                             rightVersion: "\(right.app.shortVersion) (\(right.app.buildVersion))",
                             leftSize: left.fileSize,
                             rightSize: right.fileSize,
                             appRows: appRows,
                             frameworkRows: frameworkRows,
                             entitlementRows: entitlementRows,
                             signatureRows: signatureRows,
                             binaryRows: binaryRows,
                             fileRows: fileRows,
                             addedFileCount: added,
                             removedFileCount: removed,
                             changedFileCount: changedCount,
                             fileSizeDelta: grew,
                             warnings: warnings)
    }

    // MARK: 工具

    private static func row(_ label: String, _ left: String, _ right: String) -> IPADiffRow {
        return IPADiffRow(label: label,
                          left: left.isEmpty ? "—" : left,
                          right: right.isEmpty ? "—" : right,
                          change: left == right ? .same : .changed)
    }

    private static func profileDays(_ app: IPAAppInfo) -> String {
        guard let days = app.embeddedProfileDaysLeft else { return "—" }
        if app.embeddedProfileExpired { return "已过期" }
        return "\(days) 天"
    }

    private static func valueText(_ value: Any?) -> String {
        guard let value = value else { return "—" }
        if let bool = value as? Bool { return bool ? "true" : "false" }
        if let string = value as? String { return string }
        if let array = value as? [Any] { return array.map { String(describing: $0) }.joined(separator: ", ") }
        if let dict = value as? [String: Any] {
            return FormatTool.prettyJSON(FormatTool.jsonCompatible(dict)) ?? "\(dict)"
        }
        return String(describing: value)
    }

    static func isRiskyEntitlement(_ key: String) -> Bool {
        let risky = ["get-task-allow", "platform-application", "com.apple.private",
                     "dynamic-codesigning", "run-unsigned-code", "disable-library-validation",
                     "com.apple.security.cs.debugger"]
        return risky.contains { key.contains($0) }
    }
}
