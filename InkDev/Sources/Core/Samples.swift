import Foundation
import SwiftUI
import UIKit

// MARK: - 内置示例

enum SampleLibrary {
    static func url(_ name: String) -> URL? {
        let parts = name.split(separator: ".")
        let base = parts.first.map(String.init) ?? name
        let ext = parts.count > 1 ? parts.dropFirst().joined(separator: ".") : nil
        if let direct = Bundle.main.url(forResource: base, withExtension: ext) {
            return direct
        }
        if let nested = Bundle.main.url(forResource: base, withExtension: ext, subdirectory: "SampleAssets") {
            return nested
        }
        if let resource = Bundle.main.resourceURL {
            let candidate = resource.appendingPathComponent("SampleAssets").appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: candidate.path) { return candidate }
            let flat = resource.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: flat.path) { return flat }
        }
        return nil
    }

    static var ipa: URL? { url("sample-app.ipa") }
    static var profile: URL? { url("sample-developer.mobileprovision") }
    static var p12: URL? { url("sample-developer.p12") }
    static var crash: URL? { url("sample-crash.ips") }
    static var deb: URL? { url("sample-tweak.deb") }
    static var dylib: URL? { url("sample-tweak.dylib") }
    static var profilePlist: URL? { url("sample-profile.plist") }
    static var ipaV2: URL? { url("sample-app-v2.ipa") }
    static var dsym: URL? { url("sample-app.dSYM.zip") }
    static var sqlite: URL? { url("sample.sqlite") }

    /// 三份不同异常的示例崩溃，用来演示批量分类
    static var crashBatch: [URL] {
        let names = ["sample-crash.ips", "sample-crash-abort.ips", "sample-crash-watchdog.ips"]
        return names.compactMap { url($0) }
    }

    static var sampleP12Password: String { "inkdev" }

    static func crashText() -> String? {
        guard let url = crash else { return nil }
        return FileStore.text(url)
    }

    static var jwt: String { JWTParser.sample }
}

// MARK: - 分享 / 导出

struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

// MARK: - 徽章辅助

struct StatusPill: View {
    var text: String
    var ok: Bool

    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(ok ? InkColor.jade : InkColor.cinnabar)
                .frame(width: 5, height: 5)
            Text(text)
                .font(InkFont.label(10))
                .foregroundColor(ok ? InkColor.jade : InkColor.cinnabar)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(
            Capsule().fill((ok ? InkColor.jade : InkColor.cinnabar).opacity(0.08))
        )
    }
}

struct KeyValueGrid: View {
    var rows: [(String, String)]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(rows.indices, id: \.self) { index in
                InkInfoRow(key: rows[index].0, value: rows[index].1)
                if index < rows.count - 1 {
                    Rectangle().fill(InkColor.lineFaint.opacity(0.55)).frame(height: 0.6)
                }
            }
        }
    }
}
