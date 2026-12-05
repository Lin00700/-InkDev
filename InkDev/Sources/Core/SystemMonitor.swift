import Foundation
import UIKit
import Darwin
import Combine

// MARK: - 采样模型

struct MonitorSample: Codable, Identifiable {
    let id: UUID
    let date: Date
    let cpu: Double            // 0–1，整机
    let processCPU: Double     // 0–1，单核百分比
    let residentMB: Double
    let availableMB: Double
    let thermal: String
    let battery: Double        // -1 表示未知

    init(date: Date, cpu: Double, processCPU: Double, residentMB: Double,
         availableMB: Double, thermal: String, battery: Double) {
        self.id = UUID()
        self.date = date
        self.cpu = cpu
        self.processCPU = processCPU
        self.residentMB = residentMB
        self.availableMB = availableMB
        self.thermal = thermal
        self.battery = battery
    }
}

struct SystemMetrics {
    var cpu: Double = 0
    var perCore: [Double] = []
    var processCPU: Double = 0
    var residentMemory: UInt64 = 0
    var availableMemory: UInt64 = 0
    var physicalMemory: UInt64 = ProcessInfo.processInfo.physicalMemory
    var thermalState: ProcessInfo.ThermalState = .nominal
    var thermalText: String = "正常"
    var batteryLevel: Float = -1
    var batteryState: String = "未知"
    var lowPowerMode: Bool = false
    var storageFree: Int64 = 0
    var storageTotal: Int64 = 0
    var uptime: TimeInterval = 0
    var updatedAt: Date = Date()
    var coreCount: Int = ProcessInfo.processInfo.processorCount

    var residentText: String { Humanize.byteString(residentMemory) }
    var availableText: String { Humanize.byteString(availableMemory) }
}

struct StressTestResult {
    let seconds: Double
    let iterations: Int
    let opsPerSecond: Double
    let peakResidentMB: Double
    let startResidentMB: Double
}

// MARK: - 监控中心

final class SystemMonitor: ObservableObject {
    static let shared = SystemMonitor()

    @Published private(set) var metrics = SystemMetrics()
    @Published private(set) var samples: [MonitorSample] = []
    @Published private(set) var isRunning = false

    private var timer: Timer?
    private var previousTicks: [(user: UInt32, system: UInt32, idle: UInt32, nice: UInt32)] = []
    private var previousProcessSeconds: Double = 0
    private var previousStamp: Date = Date()
    private let storeURL: URL

    private init() {
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("墨匠探针", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        storeURL = folder.appendingPathComponent("history.json")
        samples = loadHistory()
    }

    // MARK: 生命周期

    func start() {
        guard !isRunning else { return }
        isRunning = true
        UIDevice.current.isBatteryMonitoringEnabled = true
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        if let timer = timer {
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        isRunning = false
    }

    func clearHistory() {
        samples = []
        persist()
    }

    // MARK: 采样

    func refresh() {
        var next = SystemMetrics()
        let now = Date()
        let elapsed = max(0.05, now.timeIntervalSince(previousStamp))

        // CPU：两次 tick 差值
        let ticks = SystemMonitor.cpuTicks()
        if !previousTicks.isEmpty && ticks.count == previousTicks.count {
            var totalDelta: Double = 0
            var busyDelta: Double = 0
            var perCore: [Double] = []
            for index in 0..<ticks.count {
                let current = ticks[index]
                let previous = previousTicks[index]
                let user = Double(current.user &- previous.user)
                let system = Double(current.system &- previous.system)
                let idle = Double(current.idle &- previous.idle)
                let nice = Double(current.nice &- previous.nice)
                let delta = user + system + idle + nice
                if delta > 0 {
                    perCore.append(min(1, max(0, (user + system + nice) / delta)))
                    totalDelta += delta
                    busyDelta += user + system + nice
                }
            }
            next.cpu = totalDelta > 0 ? min(1, max(0, busyDelta / totalDelta)) : 0
            next.perCore = perCore
        }
        previousTicks = ticks

        // 本进程 CPU
        let processSeconds = SystemMonitor.processCPUSeconds()
        if previousProcessSeconds > 0 && processSeconds >= previousProcessSeconds {
            let delta = processSeconds - previousProcessSeconds
            next.processCPU = min(1, delta / elapsed)
        }
        previousProcessSeconds = processSeconds
        previousStamp = now

        // 内存
        next.residentMemory = SystemMonitor.residentMemory()
        next.availableMemory = SystemMonitor.availableMemory()
        next.physicalMemory = ProcessInfo.processInfo.physicalMemory

        // 热状态 / 电池
        let processInfo = ProcessInfo.processInfo
        next.thermalState = processInfo.thermalState
        next.thermalText = thermalName(processInfo.thermalState)
        next.lowPowerMode = processInfo.isLowPowerModeEnabled
        next.uptime = processInfo.systemUptime
        if UIDevice.current.isBatteryMonitoringEnabled {
            next.batteryLevel = UIDevice.current.batteryLevel
            switch UIDevice.current.batteryState {
            case .charging: next.batteryState = "充电中"
            case .full: next.batteryState = "已充满"
            case .unplugged: next.batteryState = "使用电池"
            default: next.batteryState = "未知"
            }
        }

        // 存储
        if let values = try? URL(fileURLWithPath: NSHomeDirectory())
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]) {
            next.storageFree = values.volumeAvailableCapacityForImportantUsage ?? 0
            next.storageTotal = Int64(values.volumeTotalCapacity ?? 0)
        }

        metrics = next
        appendSample(next, at: now)
    }

    private func appendSample(_ metrics: SystemMetrics, at date: Date) {
        let sample = MonitorSample(date: date,
                                   cpu: metrics.cpu,
                                   processCPU: metrics.processCPU,
                                   residentMB: Double(metrics.residentMemory) / 1024 / 1024,
                                   availableMB: Double(metrics.availableMemory) / 1024 / 1024,
                                   thermal: metrics.thermalText,
                                   battery: Double(metrics.batteryLevel))
        samples.append(sample)
        if samples.count > 240 { samples.removeFirst(samples.count - 240) }
        // 每 10 秒落一次盘，避免频繁写文件
        if samples.count % 10 == 0 { persist() }
    }

    // MARK: 持久化

    private func loadHistory() -> [MonitorSample] {
        guard let data = try? Data(contentsOf: storeURL),
              let list = try? JSONDecoder().decode([MonitorSample].self, from: data) else { return [] }
        return Array(list.suffix(240))
    }

    private func persist() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(samples) else { return }
        try? data.write(to: storeURL, options: [.atomic])
    }

    func flush() {
        persist()
    }

    var historySummary: String {
        guard !samples.isEmpty else { return "还没有历史记录" }
        let cpus = samples.map { $0.cpu }
        let average = cpus.reduce(0, +) / Double(max(1, cpus.count))
        let peak = cpus.max() ?? 0
        return String(format: "近 %d 次采样：平均 CPU %.0f%%，峰值 %.0f%%", samples.count, average * 100, peak * 100)
    }

    // MARK: Mach 采样

    private static func cpuTicks() -> [(user: UInt32, system: UInt32, idle: UInt32, nice: UInt32)] {
        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        let result = host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &cpuCount, &info, &infoCount)
        guard result == KERN_SUCCESS, let info = info, cpuCount > 0 else { return [] }
        defer {
            let size = vm_size_t(infoCount) * vm_size_t(MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: UnsafeRawPointer(info))), size)
        }
        let load = info.withMemoryRebound(to: processor_cpu_load_info_data_t.self, capacity: Int(cpuCount)) { pointer in
            return pointer
        }
        var list: [(UInt32, UInt32, UInt32, UInt32)] = []
        for index in 0..<Int(cpuCount) {
            let ticks = load[index].cpu_ticks
            list.append((ticks.0, ticks.1, ticks.2, ticks.3))
        }
        return list
    }

    private static func processCPUSeconds() -> Double {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), rebound, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        let user = Double(info.user_time.seconds) + Double(info.user_time.microseconds) / 1_000_000
        let system = Double(info.system_time.seconds) + Double(info.system_time.microseconds) / 1_000_000
        return user + system
    }

    static func residentMemory() -> UInt64 {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), rebound, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        return UInt64(info.resident_size)
    }

    static func availableMemory() -> UInt64 {
        if #available(iOS 13.0, *) {
            return UInt64(max(0, os_proc_available_memory()))
        }
        return 0
    }

    private func thermalName(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: return "正常"
        case .fair: return "偏热"
        case .serious: return "较热"
        case .critical: return "过热"
        @unknown default: return "未知"
        }
    }
}

// MARK: - 性能压测

enum SystemStressTest {
    /// 纯 CPU 压测：在指定秒数内持续做浮点运算，记录迭代次数与内存峰值
    static func run(seconds: Int, progress: ((Double) -> Void)? = nil) -> StressTestResult {
        let duration = max(1, min(seconds, 60))
        let start = Date()
        let startMemory = Double(SystemMonitor.residentMemory()) / 1024 / 1024
        var peakMemory = startMemory
        var iterations = 0
        var accumulator = 0.0
        while Date().timeIntervalSince(start) < Double(duration) {
            autoreleasepool {
                for _ in 0..<40_000 {
                    accumulator += sqrt(Double(iterations % 997) + 1.0) * 1.000001
                    iterations += 1
                }
            }
            if iterations % 200_000 == 0 {
                let memory = Double(SystemMonitor.residentMemory()) / 1024 / 1024
                peakMemory = max(peakMemory, memory)
                progress?(Date().timeIntervalSince(start) / Double(duration))
            }
        }
        let elapsed = Date().timeIntervalSince(start)
        _ = accumulator
        return StressTestResult(seconds: elapsed,
                                iterations: iterations,
                                opsPerSecond: Double(iterations) / max(0.001, elapsed),
                                peakResidentMB: peakMemory,
                                startResidentMB: startMemory)
    }
}
