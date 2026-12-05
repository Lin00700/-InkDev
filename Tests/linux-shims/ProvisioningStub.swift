import Foundation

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

    var isExpired: Bool { if let d = expirationDate { return d < Date() }; return false }
    var daysLeft: Int? { guard let d = expirationDate else { return nil }; return Int(floor(d.timeIntervalSinceNow / 86400)) }
    var appIdentifier: String { (entitlements["application-identifier"] as? String) ?? "—" }
    var isWildcard: Bool { appIdentifier.contains("*") }
}

enum ProvisioningParser {
    static func parse(data: Data, fileName: String) -> ProvisioningProfile? { return nil }
}

struct P12Inspection {
    let statusMessage: String
    let isSuccess: Bool
    let identity: X509Summary?
    let chain: [X509Summary]
    let itemCount: Int
    var allCertificates: [X509Summary] { chain }
}

enum P12Inspector {
    static func inspect(data: Data, password: String) -> P12Inspection {
        return P12Inspection(statusMessage: "stub", isSuccess: false, identity: nil, chain: [], itemCount: 0)
    }
    static func message(for status: Int32) -> String { return "" }
}
