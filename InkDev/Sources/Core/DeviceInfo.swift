import Foundation
import UIKit
import Darwin

// MARK: - 设备快照

struct DeviceSnapshot {
    let modelIdentifier: String
    let marketingName: String
    let deviceName: String
    let systemName: String
    let systemVersion: String
    let architecture: String
    let coreCount: Int
    let physicalMemory: UInt64
    let availableMemory: UInt64
    let usedMemory: UInt64
    let thermalState: String
    let thermalRaw: ProcessInfo.ThermalState
    let uptime: TimeInterval
    let storageTotal: Int64?
    let storageFree: Int64?
    let screenPoints: CGSize
    let screenPixels: CGSize
    let scale: CGFloat
    let safeArea: UIEdgeInsets
    let batteryLevel: Float
    let batteryState: String
    let lowPowerMode: Bool
    let brightness: CGFloat
    let processorCount: Int

    var memoryUsageRatio: Double {
        guard physicalMemory > 0 else { return 0 }
        return Double(usedMemory) / Double(physicalMemory)
    }

    var physicalMemoryText: String {
        Humanize.byteString(physicalMemory)
    }
}

enum DeviceInfo {

    static func snapshot() -> DeviceSnapshot {
        let process = ProcessInfo.processInfo
        let device = UIDevice.current
        device.isBatteryMonitoringEnabled = true

        let identifier = machineIdentifier()
        let screen = UIScreen.main
        let safeArea = currentSafeArea()

        let home = URL(fileURLWithPath: NSHomeDirectory())
        let values = try? home.resourceValues(forKeys: [.volumeTotalCapacityKey,
                                                       .volumeAvailableCapacityForImportantUsageKey])
        let total = values?.volumeTotalCapacity.map { Int64($0) }
        let free = values?.volumeAvailableCapacityForImportantUsage

        let batteryState: String
        switch device.batteryState {
        case .charging: batteryState = "充电中"
        case .full: batteryState = "已充满"
        case .unplugged: batteryState = "使用电池"
        case .unknown: batteryState = "未知"
        @unknown default: batteryState = "未知"
        }

        return DeviceSnapshot(modelIdentifier: identifier,
                              marketingName: marketingName(for: identifier),
                              deviceName: device.name,
                              systemName: device.systemName,
                              systemVersion: device.systemVersion,
                              architecture: architectureName(),
                              coreCount: process.activeProcessorCount,
                              physicalMemory: process.physicalMemory,
                              availableMemory: MemoryTool.availableMemory(),
                              usedMemory: MemoryTool.usedMemory(),
                              thermalState: thermalText(process.thermalState),
                              thermalRaw: process.thermalState,
                              uptime: process.systemUptime,
                              storageTotal: total,
                              storageFree: free,
                              screenPoints: screen.bounds.size,
                              screenPixels: screen.nativeBounds.size,
                              scale: screen.scale,
                              safeArea: safeArea,
                              batteryLevel: device.batteryLevel,
                              batteryState: batteryState,
                              lowPowerMode: process.isLowPowerModeEnabled,
                              brightness: screen.brightness,
                              processorCount: process.processorCount)
    }

    static func thermalText(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: return "正常"
        case .fair: return "偏热"
        case .serious: return "较热（系统可能降频）"
        case .critical: return "过热（随时可能被终止）"
        @unknown default: return "未知"
        }
    }

    static func machineIdentifier() -> String {
        var systemInfo = utsname()
        uname(&systemInfo)
        let mirror = Mirror(reflecting: systemInfo.machine)
        var identifier = ""
        for child in mirror.children {
            guard let value = child.value as? Int8, value != 0 else { continue }
            identifier.append(Character(UnicodeScalar(UInt8(value))))
        }
        return identifier.isEmpty ? "未知" : identifier
    }

    static func architectureName() -> String {
        #if arch(arm64)
        return "arm64"
        #elseif arch(x86_64)
        return "x86_64"
        #else
        return "未知"
        #endif
    }

    static func currentSafeArea() -> UIEdgeInsets {
        let scenes = UIApplication.shared.connectedScenes
        for scene in scenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows where window.isKeyWindow {
                return window.safeAreaInsets
            }
            if let window = windowScene.windows.first {
                return window.safeAreaInsets
            }
        }
        return UIEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)
    }

    static func marketingName(for identifier: String) -> String {
        let map: [String: String] = [
            "iPhone10,1": "iPhone 8", "iPhone10,4": "iPhone 8", "iPhone10,2": "iPhone 8 Plus",
            "iPhone10,5": "iPhone 8 Plus", "iPhone10,3": "iPhone X", "iPhone10,6": "iPhone X",
            "iPhone11,2": "iPhone XS", "iPhone11,4": "iPhone XS Max", "iPhone11,6": "iPhone XS Max",
            "iPhone11,8": "iPhone XR",
            "iPhone12,1": "iPhone 11", "iPhone12,3": "iPhone 11 Pro", "iPhone12,5": "iPhone 11 Pro Max",
            "iPhone12,8": "iPhone SE（第 2 代）",
            "iPhone13,1": "iPhone 12 mini", "iPhone13,2": "iPhone 12", "iPhone13,3": "iPhone 12 Pro",
            "iPhone13,4": "iPhone 12 Pro Max",
            "iPhone14,4": "iPhone 13 mini", "iPhone14,5": "iPhone 13", "iPhone14,2": "iPhone 13 Pro",
            "iPhone14,3": "iPhone 13 Pro Max", "iPhone14,6": "iPhone SE（第 3 代）",
            "iPhone14,7": "iPhone 14", "iPhone14,8": "iPhone 14 Plus",
            "iPhone15,2": "iPhone 14 Pro", "iPhone15,3": "iPhone 14 Pro Max",
            "iPhone15,4": "iPhone 15", "iPhone15,5": "iPhone 15 Plus",
            "iPhone16,1": "iPhone 15 Pro", "iPhone16,2": "iPhone 15 Pro Max",
            "iPhone17,3": "iPhone 16", "iPhone17,4": "iPhone 16 Plus",
            "iPhone17,1": "iPhone 16 Pro", "iPhone17,2": "iPhone 16 Pro Max",
            "iPhone17,5": "iPhone 16e",
            "iPod9,1": "iPod touch（第 7 代）",
            "iPad13,18": "iPad（第 10 代）", "iPad13,19": "iPad（第 10 代）",
            "iPad14,8": "iPad Air（M2）", "iPad14,9": "iPad Air（M2）",
            "iPad8,1": "iPad Pro 11 英寸（第 1 代）", "iPad8,2": "iPad Pro 11 英寸（第 1 代）",
            "iPad8,3": "iPad Pro 11 英寸（第 1 代）", "iPad8,4": "iPad Pro 11 英寸（第 1 代）",
            "iPad13,8": "iPad Pro 12.9 英寸（第 5 代）", "iPad13,9": "iPad Pro 12.9 英寸（第 5 代）",
            "iPad13,10": "iPad Pro 12.9 英寸（第 5 代）", "iPad13,11": "iPad Pro 12.9 英寸（第 5 代）",
            "iPad16,3": "iPad Pro 11 英寸（M4）", "iPad16,4": "iPad Pro 11 英寸（M4）",
            "iPad16,5": "iPad Pro 13 英寸（M4）", "iPad16,6": "iPad Pro 13 英寸（M4）"
        ]
        if let name = map[identifier] { return name }
        if identifier.hasPrefix("iPhone") { return "iPhone（\(identifier)）" }
        if identifier.hasPrefix("iPad") { return "iPad（\(identifier)）" }
        if identifier.hasPrefix("iPod") { return "iPod（\(identifier)）" }
        if identifier.hasPrefix("arm64") || identifier.hasPrefix("x86") { return "模拟器" }
        return identifier
    }
}

// MARK: - 内存读取

enum MemoryTool {
    static func availableMemory() -> UInt64 {
        let value = os_proc_available_memory()
        return value > 0 ? UInt64(value) : 0
    }

    static func usedMemory() -> UInt64 {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer -> kern_return_t in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { reboundPointer in
                task_info(mach_task_self_,
                          task_flavor_t(MACH_TASK_BASIC_INFO),
                          reboundPointer,
                          &count)
            }
        }
        if result == KERN_SUCCESS {
            return UInt64(info.resident_size)
        }
        return 0
    }

    static func virtualMemory() -> UInt64 {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer -> kern_return_t in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { reboundPointer in
                task_info(mach_task_self_,
                          task_flavor_t(MACH_TASK_BASIC_INFO),
                          reboundPointer,
                          &count)
            }
        }
        if result == KERN_SUCCESS {
            return UInt64(info.virtual_size)
        }
        return 0
    }
}

// MARK: - 内存阶梯压测

struct MemoryProbeStep: Identifiable {
    let id = UUID()
    let index: Int
    let chunkMB: Int
    let allocatedMB: Int
    let availableMB: Int
    let usedMB: Int
    let note: String
}

final class MemoryProbe: ObservableObject {
    @Published var isRunning = false
    @Published var steps: [MemoryProbeStep] = []
    @Published var allocatedMB = 0
    @Published var peakUsedMB = 0
    @Published var lastMessage = "尚未开始"
    @Published var availableMB = 0
    @Published var usedMB = 0
    @Published var headroomMB = 120

    private var blocks: [(pointer: UnsafeMutableRawPointer, bytes: Int)] = []
    private var memoryWarningObserver: NSObjectProtocol?

    init() {
        refresh()
        memoryWarningObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self = self else { return }
            self.lastMessage = "系统发出内存警告，已自动释放全部测试内存。"
            self.isRunning = false
            self.releaseAll(record: false)
        }
    }

    deinit {
        if let observer = memoryWarningObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        releaseAll(record: false)
    }

    func refresh() {
        availableMB = Int(MemoryTool.availableMemory() / 1024 / 1024)
        usedMB = Int(MemoryTool.usedMemory() / 1024 / 1024)
    }

    func start(chunkMB: Int = 32, maximumMB: Int = 3072) {
        guard !isRunning else { return }
        releaseAll(record: false)
        steps.removeAll()
        isRunning = true
        lastMessage = "正在阶梯申请内存…"
        refresh()

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            var total = 0
            var index = 1
            while total < maximumMB {
                let available = Int(MemoryTool.availableMemory() / 1024 / 1024)
                DispatchQueue.main.async {
                    self.availableMB = available
                    self.usedMB = Int(MemoryTool.usedMemory() / 1024 / 1024)
                    self.peakUsedMB = max(self.peakUsedMB, self.usedMB)
                }
                if available > 0 && available < self.headroomMB {
                    DispatchQueue.main.async {
                        self.lastMessage = "剩余可用内存只剩 \(available) MB，已到安全线，停止加压。"
                        self.isRunning = false
                    }
                    break
                }
                let bytes = chunkMB * 1024 * 1024
                guard let pointer = malloc(bytes) else {
                    DispatchQueue.main.async {
                        self.lastMessage = "系统拒绝再分配内存（malloc 返回空），这基本就是上限。"
                        self.isRunning = false
                    }
                    break
                }
                memset(pointer, 0xA5, bytes)
                self.blocks.append((pointer: pointer, bytes: bytes))
                total += chunkMB
                let used = Int(MemoryTool.usedMemory() / 1024 / 1024)
                let availableNow = Int(MemoryTool.availableMemory() / 1024 / 1024)
                let step = MemoryProbeStep(index: index,
                                           chunkMB: chunkMB,
                                           allocatedMB: total,
                                           availableMB: availableNow,
                                           usedMB: used,
                                           note: availableNow < self.headroomMB ? "接近安全线" : "正常")
                DispatchQueue.main.async {
                    self.steps.append(step)
                    self.allocatedMB = total
                    self.usedMB = used
                    self.availableMB = availableNow
                    self.peakUsedMB = max(self.peakUsedMB, used)
                    self.lastMessage = "已申请 \(total) MB，进程占用 \(used) MB。"
                }
                index += 1
                if index > 200 { break }
            }
            let success = total >= maximumMB
            DispatchQueue.main.async {
                if success {
                    self.lastMessage = "达到设定的 \(maximumMB) MB 仍未触顶；可以继续提高上限再测。"
                }
                self.isRunning = false
                self.refresh()
            }
        }
    }

    func releaseAll(record: Bool = true) {
        let freed = blocks.count
        for block in blocks {
            free(block.pointer)
        }
        blocks.removeAll()
        let wasAllocated = allocatedMB
        allocatedMB = 0
        refresh()
        if record {
            lastMessage = "已释放 \(freed) 块测试内存（约 \(wasAllocated) MB）。"
        }
    }
}

// MARK: - 性能基准

struct BenchmarkResult: Identifiable {
    let id = UUID()
    let title: String
    let value: String
    let detail: String
}

enum Benchmark {

    /// 整数运算：测 1 秒内的操作次数
    static func cpu() -> BenchmarkResult {
        let start = CFAbsoluteTimeGetCurrent()
        var accumulator: UInt64 = 0x12345678
        var operations: UInt64 = 0
        let duration: Double = 0.6
        while CFAbsoluteTimeGetCurrent() - start < duration {
            var inner: UInt64 = 0
            for i in 1...20000 {
                inner = (inner &* 1103515245) &+ UInt64(i)
                inner ^= inner >> 7
            }
            accumulator = accumulator &+ inner
            operations += 20000
        }
        let elapsed = CFAbsoluteTimeGetCurrent() - start
        let perSecond = Double(operations) / max(elapsed, 0.001)
        let checksum = String(format: "%08X", UInt32(truncatingIfNeeded: accumulator))
        return BenchmarkResult(title: "CPU 整数运算",
                               value: String(format: "%.1f M 次/秒", perSecond / 1_000_000),
                               detail: "单核紧密循环，\(String(format: "%.2f", elapsed)) 秒内完成 \(operations) 次混合乘加（校验值 \(checksum)）。数值越大越好。")
    }

    /// 磁盘写入 / 读取
    static func disk(sizeMB: Int = 8) -> BenchmarkResult {
        let directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let url = directory.appendingPathComponent("inkdev-bench.bin")
        let bytes = sizeMB * 1024 * 1024
        var payload = Data(count: bytes)
        payload.withUnsafeMutableBytes { buffer in
            guard let base = buffer.baseAddress else { return }
            memset(base, 0x5A, bytes)
        }

        let writeStart = CFAbsoluteTimeGetCurrent()
        do {
            try payload.write(to: url, options: [.atomic])
        } catch {
            return BenchmarkResult(title: "沙盒磁盘读写", value: "写入失败", detail: error.localizedDescription)
        }
        let writeElapsed = max(CFAbsoluteTimeGetCurrent() - writeStart, 0.0001)

        let readStart = CFAbsoluteTimeGetCurrent()
        let read = (try? Data(contentsOf: url)) ?? Data()
        let readElapsed = max(CFAbsoluteTimeGetCurrent() - readStart, 0.0001)
        try? FileManager.default.removeItem(at: url)

        let writeSpeed = Double(bytes) / writeElapsed / 1024 / 1024
        let readSpeed = Double(read.count) / readElapsed / 1024 / 1024
        return BenchmarkResult(title: "沙盒磁盘读写",
                               value: String(format: "写 %.0f MB/s · 读 %.0f MB/s", writeSpeed, readSpeed),
                               detail: "\(sizeMB) MB 文件写入 Caches 再读回；受闪存与文件系统缓存影响，每次结果会有波动。")
    }
}
