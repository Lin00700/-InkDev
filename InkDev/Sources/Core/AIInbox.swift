import Foundation
import Combine

// MARK: - 跨模块的 AI 上下文投递

/// 各模块点「交给 AI 解读」时，把整理好的上下文放进这里；
/// 根视图收到后切到「诊断 → AI 助手」，由它填入输入框。只在本机内存里传递。
final class AIInbox: ObservableObject {
    static let shared = AIInbox()

    struct Payload: Identifiable {
        let id = UUID()
        let title: String
        let prompt: String
    }

    @Published var pending: Payload?

    private init() {}

    func send(title: String, prompt: String) {
        pending = Payload(title: title, prompt: prompt)
    }

    func consume(_ id: UUID) {
        if pending?.id == id { pending = nil }
    }
}
