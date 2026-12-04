import SwiftUI
import UIKit

// MARK: - URL Scheme 离线测试

struct SchemeRecord: Identifiable, Codable {
    let id: UUID
    let value: String
    let date: Date
    let opened: Bool
    let note: String
}

final class SchemeTester: ObservableObject {
    @Published var records: [SchemeRecord] = []
    @Published var lastMessage = "输入一个 URL Scheme，例如 shortcuts:// 或 weixin://"
    private let storageKey = "inkdev.scheme.records"

    init() {
        load()
    }

    func load() {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let list = try? JSONDecoder().decode([SchemeRecord].self, from: data) else {
            return
        }
        records = list
    }

    func save() {
        if let data = try? JSONEncoder().encode(records) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }

    func normalize(_ text: String) -> String? {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        if !value.contains("://") {
            value = value.replacingOccurrences(of: ":", with: "")
            value += "://"
        }
        if value.range(of: "^[A-Za-z][A-Za-z0-9+.-]*://", options: .regularExpression) == nil {
            return nil
        }
        return value
    }

    func test(_ text: String) {
        guard let value = normalize(text) else {
            lastMessage = "格式不对：Scheme 必须以字母开头，例如 shortcuts:// 或 myapp://open?id=1"
            return
        }
        guard let url = URL(string: value) else {
            lastMessage = "无法组成合法的 URL。"
            return
        }
        UIApplication.shared.open(url, options: [:]) { [weak self] success in
            guard let self = self else { return }
            DispatchQueue.main.async {
                let note = success ? "系统接受了跳转（目标 App 已安装并注册）" : "系统拒绝：这台设备上没有 App 注册该 Scheme"
                self.lastMessage = success ? "已唤起：\(value)" : "没有 App 响应 \(value)"
                self.records.insert(SchemeRecord(id: UUID(), value: value, date: Date(), opened: success, note: note), at: 0)
                if self.records.count > 30 { self.records.removeLast(self.records.count - 30) }
                self.save()
            }
        }
    }

    func clear() {
        records.removeAll()
        save()
        lastMessage = "历史已清空"
    }

    /// 常见可离线尝试的 Scheme
    static let common: [(String, String)] = [
        ("shortcuts://", "快捷指令"),
        ("app-settings:", "本 App 的设置页"),
        ("prefs:root=WIFI", "系统 Wi-Fi 设置（部分系统受限）"),
        ("mailto://", "邮件"),
        ("tel://10086", "电话拨号（会弹确认）"),
        ("sms://", "短信"),
        ("maps://", "地图"),
        ("music://", "音乐"),
        ("photos-redirect://", "照片"),
        ("weixin://", "微信（若已安装）")
    ]
}

// MARK: - 字体实验室

struct FontPreviewInfo {
    let postScriptName: String
    let fullName: String
    let familyName: String
    let styleName: String
    let glyphCount: Int
    let fileSize: Int
    let fileName: String
    let registered: Bool
    let registerMessage: String
}

enum FontLaboratory {
    static func load(url: URL) -> (info: FontPreviewInfo?, error: String?) {
        guard let data = FileStore.data(url) else {
            return (nil, "读不到字体文件。")
        }
        guard data.count > 100 else {
            return (nil, "文件太小，不像字体。")
        }
        guard let provider = CGDataProvider(data: data as CFData) else {
            return (nil, "无法读取字体数据。")
        }
        guard let cgFont = CGFont(provider) else {
            return (nil, "这不是 CoreGraphics 认识的字体格式（支持 .ttf / .otf / .ttc）。")
        }

        var registerMessage = ""
        var registered = false
        var errorRef: Unmanaged<CFError>?
        let ok = CTFontManagerRegisterGraphicsFont(cgFont, &errorRef)
        if ok {
            registered = true
            registerMessage = "已注册到当前进程，可以直接用下面的 PostScript 名渲染。"
        } else {
            var reason = "未知原因"
            var alreadyRegistered = false
            if let cfError = errorRef?.takeRetainedValue() {
                if let description = CFErrorCopyDescription(cfError) as String? {
                    reason = description
                }
                if CFErrorGetCode(cfError) == 105 {
                    alreadyRegistered = true
                }
            }
            if alreadyRegistered {
                registered = true
                registerMessage = "这个字体之前已经注册过，可直接使用。"
            } else {
                registerMessage = "注册失败：\(reason)。仍然可以查看字体内部名称。"
            }
        }

        let postScript = (cgFont.postScriptName as String?) ?? "（无 PostScript 名）"
        let font = CTFontCreateWithGraphicsFont(cgFont, 32, nil, nil)
        let fullName = CTFontCopyFullName(font) as String
        let family = CTFontCopyFamilyName(font) as String
        var style = ""
        if let localized = CTFontCopyLocalizedName(font, kCTFontStyleNameKey, nil) {
            style = localized as String
        }
        let glyphs = Int(CTFontGetGlyphCount(font))

        let info = FontPreviewInfo(postScriptName: postScript,
                                   fullName: fullName,
                                   familyName: family,
                                   styleName: style.isEmpty ? "常规" : style,
                                   glyphCount: glyphs,
                                   fileSize: data.count,
                                   fileName: url.lastPathComponent,
                                   registered: registered,
                                   registerMessage: registerMessage)
        return (info, nil)
    }
}
