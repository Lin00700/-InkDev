import SwiftUI
import CoreHaptics
import UIKit

// MARK: - 震动模型

struct HapticStep: Identifiable {
    let id = UUID()
    var intensity: Double
    var sharpness: Double
    var delay: Double
    var duration: Double
    var label: String
}

struct HapticPreset: Identifiable {
    let id = UUID()
    let name: String
    let detail: String
    let steps: [HapticStep]

    static let all: [HapticPreset] = [
        HapticPreset(name: "轻点", detail: "强度 0.4 · 锐度 0.3，像纸页轻响",
                     steps: [HapticStep(intensity: 0.4, sharpness: 0.3, delay: 0, duration: 0, label: "轻")]),
        HapticPreset(name: "重击", detail: "强度 1.0 · 锐度 0.8，干脆利落",
                     steps: [HapticStep(intensity: 1.0, sharpness: 0.8, delay: 0, duration: 0, label: "重")]),
        HapticPreset(name: "双击", detail: "两下短促，间隔 0.12 秒",
                     steps: [HapticStep(intensity: 0.75, sharpness: 0.5, delay: 0, duration: 0, label: "一"),
                             HapticStep(intensity: 0.75, sharpness: 0.5, delay: 0.12, duration: 0, label: "二")]),
        HapticPreset(name: "心跳", detail: "强弱两拍，像一次心跳",
                     steps: [HapticStep(intensity: 1.0, sharpness: 0.2, delay: 0, duration: 0, label: "咚"),
                             HapticStep(intensity: 0.55, sharpness: 0.15, delay: 0.18, duration: 0, label: "哒"),
                             HapticStep(intensity: 0.9, sharpness: 0.2, delay: 0.85, duration: 0, label: "咚"),
                             HapticStep(intensity: 0.5, sharpness: 0.15, delay: 1.03, duration: 0, label: "哒")]),
        HapticPreset(name: "机关枪", detail: "八连发，递减强度",
                     steps: (0..<8).map { index in
                         HapticStep(intensity: 1.0 - Double(index) * 0.09,
                                    sharpness: 0.9,
                                    delay: Double(index) * 0.065,
                                    duration: 0,
                                    label: "…")
                     }),
        HapticPreset(name: "长鸣", detail: "持续 0.8 秒的连续震动",
                     steps: [HapticStep(intensity: 0.8, sharpness: 0.4, delay: 0, duration: 0.8, label: "长")]),
        HapticPreset(name: "失败", detail: "三下低沉的否定的声音",
                     steps: [HapticStep(intensity: 0.9, sharpness: 0.15, delay: 0, duration: 0, label: "一"),
                             HapticStep(intensity: 0.7, sharpness: 0.15, delay: 0.14, duration: 0, label: "二"),
                             HapticStep(intensity: 0.5, sharpness: 0.15, delay: 0.28, duration: 0, label: "三")])
    ]
}

// MARK: - 震动实验室

final class HapticLab: ObservableObject {
    @Published var supported = false
    @Published var status = "未播放"
    @Published var isPlaying = false
    @Published var lastPresetName = ""

    private var engine: CHHapticEngine?

    init() {
        supported = CHHapticEngine.capabilitiesForHardware().supportsHaptics
        prepareEngine()
    }

    func prepareEngine() {
        guard supported else {
            status = "这台设备没有 Taptic 马达（iPad / 模拟器不支持 CoreHaptics）。"
            return
        }
        do {
            let newEngine = try CHHapticEngine()
            newEngine.playsHapticsOnly = true
            newEngine.isAutoShutdownEnabled = true
            newEngine.stoppedHandler = { [weak self] reason in
                DispatchQueue.main.async {
                    self?.status = "震动引擎已停止（原因 \(reason.rawValue)）"
                    self?.isPlaying = false
                }
            }
            newEngine.resetHandler = { [weak self, weak newEngine] in
                try? newEngine?.start()
                DispatchQueue.main.async {
                    self?.status = "震动引擎已重置并重启"
                }
            }
            engine = newEngine
            try newEngine.start()
            status = "震动引擎就绪"
        } catch {
            status = "震动引擎启动失败：\(error.localizedDescription)"
        }
    }

    func play(_ preset: HapticPreset) {
        lastPresetName = preset.name
        play(steps: preset.steps, name: preset.name)
    }

    func play(steps: [HapticStep], name: String) {
        guard supported else {
            status = "设备不支持 CoreHaptics，改用系统轻震。"
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            return
        }
        if engine == nil { prepareEngine() }
        guard let engine = engine else { return }

        do {
            try engine.start()
        } catch {
            status = "引擎启动失败：\(error.localizedDescription)"
            return
        }

        var events: [CHHapticEvent] = []
        for step in steps {
            let parameters = [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: Float(step.intensity)),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: Float(step.sharpness))
            ]
            if step.duration > 0 {
                events.append(CHHapticEvent(eventType: .hapticContinuous,
                                            parameters: parameters,
                                            relativeTime: step.delay,
                                            duration: step.duration))
            } else {
                events.append(CHHapticEvent(eventType: .hapticTransient,
                                            parameters: parameters,
                                            relativeTime: step.delay))
            }
        }

        do {
            let pattern = try CHHapticPattern(events: events, parameters: [])
            let player = try engine.makePlayer(with: pattern)
            try player.start(atTime: CHHapticTimeImmediate)
            status = "正在播放「\(name)」，共 \(steps.count) 个震动事件"
            isPlaying = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
                self?.isPlaying = false
            }
        } catch {
            status = "播放失败：\(error.localizedDescription)"
            isPlaying = false
        }
    }

    func systemImpact(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        let generator = UIImpactFeedbackGenerator(style: style)
        generator.prepare()
        generator.impactOccurred()
        let name: String
        switch style {
        case .light: name = "轻度"
        case .medium: name = "中度"
        case .heavy: name = "重度"
        case .soft: name = "柔和"
        case .rigid: name = "生硬"
        @unknown default: name = "默认"
        }
        status = "已发出系统 \(name) 冲击反馈"
    }
}
