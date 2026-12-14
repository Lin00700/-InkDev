import Foundation
import Combine

/// 「用其他应用打开 → 墨匠」的统一入口。
///
/// 从「文件」App、全能签、微信等处把 .ipa / .deb / 证书 / 崩溃日志交给墨匠时，
/// 先把文件复制进沙盒，再按后缀自动切到对应模块并开始解析。
final class InkImportRouter: ObservableObject {
    static let shared = InkImportRouter()

    struct Request: Identifiable {
        let id = UUID()
        let url: URL
        let kind: FileKind

        var module: InkModule { kind.module }
    }

    /// 等待对应模块接手的文件；模块取走后会清空，避免重复解析
    @Published private(set) var pending: Request?
    /// 给根视图弹提示用（不认识的后缀、复制失败等）
    @Published var message: String?

    private init() {}

    /// 最近一次接受的「文件名 + 时间」，用来吸掉同一文件的双重回调
    /// （Inbox 扫描与 onOpenURL 可能先后报同一个文件）
    private var lastAccept: (name: String, time: Date)?

    /// 处理外部打开的文件 URL
    func accept(url: URL) {
        // Inbox 扫描已经先一步收走并删掉的文件，onOpenURL 再来一次时会不存在
        guard FileManager.default.fileExists(atPath: url.path) else { return }

        let name = url.lastPathComponent
        let now = Date()
        if let last = lastAccept, last.name == name, now.timeIntervalSince(last.time) < 5 {
            return
        }

        let ext = url.pathExtension.lowercased()
        guard let kind = FileKind.kind(forExtension: ext) else {
            lastAccept = (name, now)
            let display = ext.isEmpty ? "没有后缀的文件" : ".\(ext) 文件"
            message = "墨匠还不认识\(display)。能导入的是：.ipa、.deb、.dylib、.mobileprovision、.p12、.ips / .crash、.dSYM.zip、.sqlite / .db、.plist / .json、.ttf / .otf / .ttc。"
            return
        }

        switch FileStore.stageFile(at: url) {
        case .success(let staged):
            lastAccept = (name, now)
            pending = Request(url: staged, kind: kind)
            removeInboxCopy(url)
        case .failure(let failure):
            message = failure.message
        }
    }

    /// 模块接走这一次导入
    func consume(_ request: Request) {
        if pending?.id == request.id {
            pending = nil
        }
    }

    /// 冷启动 / 从后台回来时兜底扫一遍 Inbox：
    /// `LSSupportsOpeningDocumentsInPlace = false` 时，系统「用墨匠打开」的文件会先落到这里。
    func importInboxIfNeeded() {
        let inbox = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Inbox", isDirectory: true)
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: inbox,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return }

        for url in items {
            let isFile = (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) ?? false
            if isFile {
                accept(url: url)
            }
        }
    }

    private func removeInboxCopy(_ url: URL) {
        guard url.path.contains("/Inbox/") else { return }
        try? FileManager.default.removeItem(at: url)
    }
}
