import Foundation
import Security

// MARK: - 描述文件

struct ProvisioningProfile {
    let name: String
    let appIDName: String
    let teamName: String
    let teamIdentifiers: [String]
    let applicationIdentifierPrefix: [String]
    let uuid: String
    let version: Int
    let creationDate: Date?
    let expirationDate: Date?
    let platforms: [String]
    let devices: [String]
    let provisionsAllDevices: Bool
    let isXcodeManaged: Bool
    let timeToLive: Int?
    let entitlements: [String: Any]
    let certificates: [X509Summary]
    let rawXML: String
    let fileSize: Int

    var isExpired: Bool {
        guard let expirationDate = expirationDate else { return false }
        return expirationDate < Date()
    }

    var daysLeft: Int? {
        guard let expirationDate = expirationDate else { return nil }
        return Int(floor(expirationDate.timeIntervalSinceNow / 86400.0))
    }

    var appIdentifier: String {
        if let value = entitlements["application-identifier"] as? String { return value }
        return ""
    }

    var isWildcard: Bool {
        return appIdentifier.hasSuffix("*")
    }
}

enum ProvisioningParser {
    static func parse(data: Data, fileName: String) -> ProvisioningProfile? {
        // 描述文件是 CMS 包裹的 XML，直接找 plist 片段；也兼容裸 XML / 二进制 plist
        var xml = data.extractPlistXML()
        if xml == nil {
            if let text = String(data: data, encoding: .utf8), text.contains("<plist") {
                xml = text
            }
        }
        var plistData: Data
        if let xml = xml, let encoded = xml.data(using: .utf8) {
            plistData = encoded
        } else {
            plistData = data
        }

        var format = PropertyListSerialization.PropertyListFormat.xml
        guard let object = try? PropertyListSerialization.propertyList(from: plistData,
                                                                       options: [],
                                                                       format: &format),
              let dict = object as? [String: Any] else {
            return nil
        }
        let name = dict["Name"] as? String ?? fileName
        let appIDName = dict["AppIDName"] as? String ?? "—"
        let teamName = dict["TeamName"] as? String ?? "—"
        let teamIDs = dict["TeamIdentifier"] as? [String] ?? []
        let prefix = dict["ApplicationIdentifierPrefix"] as? [String] ?? []
        let uuid = dict["UUID"] as? String ?? "—"
        let version = dict["Version"] as? Int ?? 0
        let created = dict["CreationDate"] as? Date
        let expiration = dict["ExpirationDate"] as? Date
        let platforms = dict["Platform"] as? [String] ?? []
        let devices = dict["ProvisionedDevices"] as? [String] ?? []
        let allDevices = (dict["ProvisionsAllDevices"] as? Bool) ?? false
        let managed = (dict["IsXcodeManaged"] as? Bool) ?? false
        let ttl = dict["TimeToLive"] as? Int
        let entitlements = dict["Entitlements"] as? [String: Any] ?? [:]
        let certData = dict["DeveloperCertificates"] as? [Data] ?? []
        let certificates = certData.map { X509Parser.summary(der: $0) }

        let xmlText = xml ?? "（描述文件内没有找到可读的 XML 片段）"
        return ProvisioningProfile(name: name,
                                   appIDName: appIDName,
                                   teamName: teamName,
                                   teamIdentifiers: teamIDs,
                                   applicationIdentifierPrefix: prefix,
                                   uuid: uuid,
                                   version: version,
                                   creationDate: created,
                                   expirationDate: expiration,
                                   platforms: platforms,
                                   devices: devices,
                                   provisionsAllDevices: allDevices,
                                   isXcodeManaged: managed,
                                   timeToLive: ttl,
                                   entitlements: entitlements,
                                   certificates: certificates,
                                   rawXML: xmlText,
                                   fileSize: data.count)
    }
}

// MARK: - p12 证书包

struct P12Inspection {
    let statusMessage: String
    let isSuccess: Bool
    let identity: X509Summary?
    let chain: [X509Summary]
    let itemCount: Int

    var allCertificates: [X509Summary] {
        var list: [X509Summary] = []
        if let identity = identity { list.append(identity) }
        for cert in chain where cert.sha256 != identity?.sha256 {
            list.append(cert)
        }
        return list
    }
}

enum P12Inspector {
    static func inspect(data: Data, password: String) -> P12Inspection {
        var itemsRef: CFArray?
        let options: [String: Any] = [kSecImportExportPassphrase as String: password]
        let status = SecPKCS12Import(data as CFData, options as CFDictionary, &itemsRef)

        guard status == errSecSuccess else {
            return P12Inspection(statusMessage: message(for: status),
                                 isSuccess: false,
                                 identity: nil,
                                 chain: [],
                                 itemCount: 0)
        }
        guard let items = itemsRef as? [[String: Any]], !items.isEmpty else {
            return P12Inspection(statusMessage: "证书包能打开，但里面没有可用的身份（可能只有公钥证书）。",
                                 isSuccess: false,
                                 identity: nil,
                                 chain: [],
                                 itemCount: 0)
        }

        var identitySummary: X509Summary? = nil
        var chainSummaries: [X509Summary] = []

        for item in items {
            if let identityRef = item[kSecImportItemIdentity as String] {
                let identity = identityRef as! SecIdentity
                var certificateRef: SecCertificate?
                if SecIdentityCopyCertificate(identity, &certificateRef) == errSecSuccess,
                   let certificate = certificateRef {
                    let der = SecCertificateCopyData(certificate) as Data
                    identitySummary = X509Parser.summary(der: der)
                }
            }
            if let chain = item[kSecImportItemCertChain as String] as? [SecCertificate] {
                for certificate in chain {
                    let der = SecCertificateCopyData(certificate) as Data
                    let summary = X509Parser.summary(der: der)
                    if !chainSummaries.contains(where: { $0.sha256 == summary.sha256 }) {
                        chainSummaries.append(summary)
                    }
                }
            }
        }

        if identitySummary == nil && chainSummaries.isEmpty {
            return P12Inspection(statusMessage: "证书包已解锁，但没有读到身份证书。",
                                 isSuccess: false,
                                 identity: nil,
                                 chain: [],
                                 itemCount: items.count)
        }

        let message = identitySummary == nil
            ? "已解锁证书包（只有证书链，没有私钥）。"
            : "密码正确，已读到身份证书与私钥。"
        return P12Inspection(statusMessage: message,
                             isSuccess: true,
                             identity: identitySummary,
                             chain: chainSummaries,
                             itemCount: items.count)
    }

    static func message(for status: OSStatus) -> String {
        switch status {
        case errSecAuthFailed:
            return "密码不对：这份 .p12 打不开。请确认导出时设置的密码（区分大小写），或重新导出一次。"
        case errSecDecode:
            return "文件格式不对：这不像一份 .p12 / .pfx。确认后缀和来源，别把描述文件改后缀当证书。"
        case errSecItemNotFound:
            return "系统没有找到可导入的身份，文件可能已损坏。"
        case errSecUnimplemented:
            return "系统不支持这种加密方式的证书包。"
        default:
            return "导入失败（系统状态码 \(status)）。先确认密码，再确认文件完整。"
        }
    }
}
