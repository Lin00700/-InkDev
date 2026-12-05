import SwiftUI

// MARK: - 主页面

struct ProbeMonitorView: View {
    @StateObject private var probe = MemoryProbe()
    @State private var snapshot: DeviceSnapshot?
    @State private var results: [BenchmarkResult] = []
    @State private var isBenchmarking = false
    @State private var showDemo = false

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 14) {
                InkPageHeader(title: "Jetsam 内存 & 性能探针",
                              subtitle: "测出这台手机、这张证书下真正能用的内存天花板，顺带跑 CPU 与磁盘基准",
                              seal: "测")
                StepGuideView(steps: [
                    "先关掉其他大 App，让可用内存接近真实值。",
                    "点「开始阶梯压测」，每 32 MB 申请一次并实时记录，到安全线自动停。",
                    "点「立即释放」清空测试内存；结果只反映当前证书与系统状态。"
                ], footNote: "压测会在内存不足前主动停手（剩余 120 MB），但极端情况下系统仍可能回收后台 App，属正常现象。")

                HStack(spacing: 8) {
                    SampleButton(title: "加载示例读数", subtitle: "iPhone 15 Pro 的完整测量结果") {
                        showDemo = true
                    }
                    Spacer(minLength: 0)
                    InkTapButton(title: "刷新读数", icon: "arrow.clockwise") {
                        snapshot = DeviceInfo.snapshot()
                        probe.refresh()
                    }
                }

                if showDemo {
                    demoCard
                }

                if let snapshot = snapshot {
                    liveCard(snapshot)
                }

                memoryGaugeCard
                memoryTestCard
                benchmarkCard

                GlossaryLink(detail: "os_proc_available_memory、Jetsam、thermalState、utsname…")
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 26)
        }
        .onAppear {
            snapshot = DeviceInfo.snapshot()
            probe.refresh()
        }
        .onDisappear {
            probe.releaseAll(record: false)
        }
    }

    // MARK: 示例读数

    private var demoCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                InkBadge(text: "示例数据", color: InkColor.gold)
                Text("iPhone 15 Pro · iOS 17.4 · 免费证书")
                    .font(InkFont.body(10))
                    .foregroundColor(InkColor.inkFaint)
                Spacer(minLength: 0)
                Button("收起") { showDemo = false }
                    .font(InkFont.label(10))
                    .foregroundColor(InkColor.inkFaint)
            }
            FactStrip(items: [("可用内存", "2.41 GB"), ("压测峰值", "3.02 GB"), ("CPU", "184 M/s")])
            KeyValueGrid(rows: [
                ("机型代号", "iPhone15,2"),
                ("物理内存", "8.00 GB"),
                ("进程占用", "186 MB"),
                ("热状态", "正常（nominal）"),
                ("运行时长", "3 天 4 小时"),
                ("存储可用", "182.4 GB / 256 GB"),
                ("屏幕", "393×852 pt · 3x"),
                ("安全区", "上 59 · 下 34 pt")
            ])
            Text("这是一份真实结构的记录，用来对照你自己的测量结果；点「刷新读数」看本机实时数据。")
                .font(InkFont.body(9.5))
                .foregroundColor(InkColor.inkFaint)
                .fixedSize(horizontal: false, vertical: true)
        }
        .inkCard(tint: InkColor.gold.opacity(0.06))
    }

    // MARK: 实时设备

    private func liveCard(_ snapshot: DeviceSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 9) {
                SealStamp(text: "机", size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(snapshot.marketingName)
                        .font(InkFont.heading(16))
                        .foregroundColor(InkColor.ink)
                    Text(snapshot.modelIdentifier + " · " + snapshot.architecture + " · " + "\(snapshot.coreCount) 核")
                        .font(InkFont.body(10))
                        .foregroundColor(InkColor.inkFaint)
                }
                Spacer(minLength: 0)
                thermalBadge(snapshot)
            }

            InkDivider()

            KeyValueGrid(rows: [
                ("系统", snapshot.systemName + " " + snapshot.systemVersion),
                ("物理内存", snapshot.physicalMemoryText),
                ("可用内存", Humanize.byteString(snapshot.availableMemory)),
                ("本次占用", Humanize.byteString(snapshot.usedMemory)),
                ("运行时长", Humanize.duration(snapshot.uptime)),
                ("存储可用", storageText(snapshot)),
                ("电池", batteryText(snapshot)),
                ("低电量模式", snapshot.lowPowerMode ? "已开启" : "关闭"),
                ("屏幕点", String(format: "%.0f×%.0f", snapshot.screenPoints.width, snapshot.screenPoints.height)),
                ("屏幕像素", String(format: "%.0f×%.0f", snapshot.screenPixels.width, snapshot.screenPixels.height))
            ])

            HStack {
                TermChipKey(key: "utsname")
                TermChipKey(key: "thermal-state")
                Spacer(minLength: 0)
            }
        }
        .inkCard()
    }

    private func thermalBadge(_ snapshot: DeviceSnapshot) -> some View {
        let color: Color
        switch snapshot.thermalRaw {
        case .nominal: color = InkColor.jade
        case .fair: color = InkColor.gold
        case .serious: color = InkColor.ochre
        case .critical: color = InkColor.cinnabar
        @unknown default: color = InkColor.inkFaint
        }
        return VStack(spacing: 1) {
            Image(systemName: "thermometer")
                .font(.system(size: 12, weight: .medium))
            Text(snapshot.thermalState)
                .font(InkFont.label(8.5))
                .lineLimit(1)
        }
        .foregroundColor(color)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(color.opacity(0.08)))
    }

    private func storageText(_ snapshot: DeviceSnapshot) -> String {
        guard let free = snapshot.storageFree else { return "—" }
        let total = snapshot.storageTotal ?? 0
        return Humanize.bytes(free) + " / " + Humanize.bytes(total)
    }

    private func batteryText(_ snapshot: DeviceSnapshot) -> String {
        if snapshot.batteryLevel < 0 { return snapshot.batteryState }
        return String(format: "%.0f%%", snapshot.batteryLevel * 100) + " · " + snapshot.batteryState
    }

    // MARK: 内存仪表

    private var memoryGaugeCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            InkSectionTitle(title: "内存水位", hint: "本进程视角")
            HStack(alignment: .bottom, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Humanize.byteString(UInt64(max(0, probe.availableMB) * 1024 * 1024)))
                        .font(InkFont.heading(22))
                        .foregroundColor(InkColor.jade)
                    Text("还能申请")
                        .font(InkFont.body(9.5))
                        .foregroundColor(InkColor.inkFaint)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(probe.usedMB) MB")
                        .font(InkFont.heading(17))
                        .foregroundColor(InkColor.ink)
                    Text("已占用")
                        .font(InkFont.body(9.5))
                        .foregroundColor(InkColor.inkFaint)
                }
                if probe.peakUsedMB > 0 {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(probe.peakUsedMB) MB")
                            .font(InkFont.heading(17))
                            .foregroundColor(InkColor.cinnabar)
                        Text("本次峰值")
                            .font(InkFont.body(9.5))
                            .foregroundColor(InkColor.inkFaint)
                    }
                }
                Spacer(minLength: 0)
            }
            if let snapshot = snapshot {
                let usedRatio = Double(probe.usedMB) / max(1.0, Double(snapshot.physicalMemory / 1024 / 1024))
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(InkColor.lineFaint.opacity(0.6))
                        Capsule()
                            .fill(InkColor.ink.opacity(0.55))
                            .frame(width: max(4, proxy.size.width * CGFloat(min(1.0, usedRatio * 6))))
                    }
                }
                .frame(height: 7)
                Text("整机物理内存 \(snapshot.physicalMemoryText)；条形按「本次占用 ÷ 整机」放大 6 倍显示，方便看变化。")
                    .font(InkFont.body(9))
                    .foregroundColor(InkColor.inkFaint)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                TermChipKey(key: "available-memory")
                TermChipKey(key: "mach-task-info")
                Spacer(minLength: 0)
            }
        }
        .inkCard()
    }

    // MARK: 压测

    private var memoryTestCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            InkSectionTitle(title: "阶梯压测", hint: "每步 32 MB，安全线 120 MB")
            HStack(spacing: 8) {
                InkTapButton(title: probe.isRunning ? "正在测量…" : "开始阶梯压测",
                             icon: "arrow.up.forward",
                             filled: true) {
                    probe.start(chunkMB: 32, maximumMB: 3072)
                }
                InkTapButton(title: "立即释放", icon: "trash") {
                    probe.releaseAll()
                }
                Spacer(minLength: 0)
            }
            if !probe.lastMessage.isEmpty {
                InkNotice(level: probe.isRunning ? .info : .warning, text: probe.lastMessage)
            }
            if !probe.steps.isEmpty {
                VStack(spacing: 4) {
                    HStack {
                        Text("步").frame(width: 26, alignment: .leading)
                        Text("累计").frame(width: 62, alignment: .leading)
                        Text("占用").frame(width: 62, alignment: .leading)
                        Text("剩余").frame(width: 62, alignment: .leading)
                        Spacer(minLength: 0)
                    }
                    .font(InkFont.label(8.5))
                    .foregroundColor(InkColor.inkFaint)
                    ForEach(probe.steps.suffix(14)) { step in
                        HStack {
                            Text("\(step.index)").frame(width: 26, alignment: .leading)
                            Text("\(step.allocatedMB) MB").frame(width: 62, alignment: .leading)
                            Text("\(step.usedMB) MB").frame(width: 62, alignment: .leading)
                            Text("\(step.availableMB) MB").frame(width: 62, alignment: .leading)
                            Spacer(minLength: 0)
                            if step.note != "正常" {
                                InkBadge(text: step.note, color: InkColor.ochre)
                            }
                        }
                        .font(InkFont.mono(9))
                        .foregroundColor(InkColor.inkSoft)
                    }
                }
            }
        }
        .inkCard()
    }

    // MARK: 基准

    private var benchmarkCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            InkSectionTitle(title: "性能基准", hint: "本机实测，仅供纵向对比")
            HStack(spacing: 8) {
                InkTapButton(title: "测 CPU", icon: "cpu") {
                    isBenchmarking = true
                    DispatchQueue.global(qos: .userInitiated).async {
                        let result = Benchmark.cpu()
                        DispatchQueue.main.async {
                            results.insert(result, at: 0)
                            isBenchmarking = false
                        }
                    }
                }
                InkTapButton(title: "测磁盘", icon: "internaldrive") {
                    isBenchmarking = true
                    DispatchQueue.global(qos: .userInitiated).async {
                        let result = Benchmark.disk()
                        DispatchQueue.main.async {
                            results.insert(result, at: 0)
                            isBenchmarking = false
                        }
                    }
                }
                Spacer(minLength: 0)
                if isBenchmarking {
                    ProgressView().tint(InkColor.cinnabar)
                }
            }
            ForEach(results) { result in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(result.title)
                            .font(InkFont.label(11.5))
                            .foregroundColor(InkColor.ink)
                        Spacer(minLength: 0)
                        Text(result.value)
                            .font(InkFont.mono(10.5))
                            .foregroundColor(InkColor.cinnabar)
                    }
                    Text(result.detail)
                        .font(InkFont.body(9.5))
                        .foregroundColor(InkColor.inkFaint)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 4)
            }
            if results.isEmpty {
                Text("点上面的按钮开始测量。数值会随温度、后台任务变化，建议同一状态下对比。")
                    .font(InkFont.body(10.5))
                    .foregroundColor(InkColor.inkFaint)
            }
        }
        .inkCard()
    }
}
