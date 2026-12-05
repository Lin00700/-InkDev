import SwiftUI

// MARK: - 系统监控

struct SystemMonitorView: View {
    @StateObject private var monitor = SystemMonitor.shared
    @State private var stressSeconds = 10
    @State private var stressResult: StressTestResult?
    @State private var isStressing = false
    @State private var showMemoryProbe = false

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 14) {
                FeatureHeader(seal: "控",
                              title: "iPhone 系统监控中心",
                              subtitle: "CPU、内存、电池、热状态、存储实时读数，外加性能压测与历史曲线",
                              badge: "实时")
                StepGuideView(title: "怎么读", steps: [
                    "启动后每秒采样一次；CPU 为整机占用，另外给出本进程单核占比。",
                    "热状态只有系统四档（正常 / 偏热 / 较热 / 过热），iOS 不公开精确摄氏度。",
                    "压测只跑 10–60 秒，结束后把峰值与历史一起看，避免边充电边测。"
                ])

                liveCard
                coreCard
                stressCard
                historyCard

                Button {
                    showMemoryProbe = true
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "memorychip")
                            .font(.system(size: 12, weight: .semibold))
                        Text("打开 Jetsam 内存阶梯压测与基准")
                            .font(InkFont.label(11.5))
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                    }
                    .foregroundColor(InkColor.cinnabar)
                    .padding(11)
                    .background(RoundedRectangle(cornerRadius: 10).fill(InkColor.paperRaised)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(InkColor.lineFaint, lineWidth: 0.8)))
                }
                .buttonStyle(.plain)

                GlossaryLink(detail: "Jetsam、thermalState、resident memory、CPU tick…点开看")
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 26)
        }
        .onAppear { monitor.start() }
        .onDisappear { monitor.flush() }
        .sheet(isPresented: $showMemoryProbe) {
            ZStack {
                PaperBackground()
                ProbeMonitorView()
            }
        }
    }

    // MARK: 实时

    private var liveCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 9) {
                SealStamp(text: "机", size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(DeviceInfo.marketingName(for: DeviceInfo.machineIdentifier()))
                        .font(InkFont.heading(16))
                        .foregroundColor(InkColor.ink)
                    Text("\(monitor.metrics.coreCount) 核 · 物理内存 \(Humanize.byteString(monitor.metrics.physicalMemory))")
                        .font(InkFont.body(9.8))
                        .foregroundColor(InkColor.inkFaint)
                }
                Spacer(minLength: 0)
                RiskPill(text: monitor.metrics.thermalText, color: thermalColor)
            }

            HStack(spacing: 12) {
                gauge(title: "整机 CPU", value: monitor.metrics.cpu * 100, suffix: "%", color: InkColor.cinnabar)
                gauge(title: "本进程", value: monitor.metrics.processCPU * 100, suffix: "%", color: InkColor.gold)
                gauge(title: "可用内存", value: Double(monitor.metrics.availableMemory) / 1024 / 1024, suffix: " MB",
                      color: InkColor.jade, isRaw: true)
            }

            KeyValueGrid(rows: [
                ("本进程占用", monitor.metrics.residentText),
                ("可用内存", monitor.metrics.availableText),
                ("热状态", monitor.metrics.thermalText + thermalNote),
                ("电池", batteryText),
                ("低电量模式", monitor.metrics.lowPowerMode ? "已开启" : "关闭"),
                ("存储可用", Humanize.bytes(monitor.metrics.storageFree) + " / " + Humanize.bytes(monitor.metrics.storageTotal)),
                ("运行时长", Humanize.duration(monitor.metrics.uptime)),
                ("采样", Humanize.shortDate(monitor.metrics.updatedAt))
            ])

            HStack(spacing: 8) {
                InkTapButton(title: monitor.isRunning ? "停止采样" : "开始采样", icon: monitor.isRunning ? "pause" : "play") {
                    if monitor.isRunning { monitor.stop() } else { monitor.start() }
                }
                InkTapButton(title: "立即刷新", icon: "arrow.clockwise") { monitor.refresh() }
                Spacer(minLength: 0)
            }
        }
        .inkCard()
    }

    private func gauge(title: String, value: Double, suffix: String, color: Color, isRaw: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(InkFont.body(9))
                .foregroundColor(InkColor.inkFaint)
            Text(isRaw ? String(format: "%.0f", value) + suffix : String(format: "%.0f", value) + suffix)
                .font(InkFont.heading(17))
                .foregroundColor(color)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(InkColor.lineFaint.opacity(0.5))
                    Capsule().fill(color.opacity(0.65))
                        .frame(width: max(2, proxy.size.width * CGFloat(min(1, isRaw ? value / 2048 : value / 100))))
                }
            }
            .frame(height: 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var batteryText: String {
        if monitor.metrics.batteryLevel < 0 { return monitor.metrics.batteryState }
        return String(format: "%.0f%%", monitor.metrics.batteryLevel * 100) + " · " + monitor.metrics.batteryState
    }

    private var thermalNote: String {
        switch monitor.metrics.thermalState {
        case .nominal: return "（系统不提供精确温度）"
        case .fair, .serious: return "（建议降负载）"
        case .critical: return "（系统可能降频）"
        @unknown default: return ""
        }
    }

    private var thermalColor: Color {
        switch monitor.metrics.thermalState {
        case .nominal: return InkColor.jade
        case .fair: return InkColor.gold
        case .serious: return InkColor.ochre
        case .critical: return InkColor.cinnabar
        @unknown default: return InkColor.inkFaint
        }
    }

    // MARK: 每核

    private var coreCard: some View {
        FoldCard(title: "每个核心", subtitle: "\(monitor.metrics.perCore.count) 个", initiallyExpanded: false) {
            if monitor.metrics.perCore.isEmpty {
                Text("第一次采样后显示；需要先运行一秒以上。")
                    .font(InkFont.body(10))
                    .foregroundColor(InkColor.inkFaint)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 42), spacing: 6)], spacing: 6) {
                    ForEach(monitor.metrics.perCore.indices, id: \.self) { index in
                        VStack(spacing: 2) {
                            ZStack(alignment: .bottom) {
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(InkColor.lineFaint.opacity(0.4))
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(InkColor.cinnabar.opacity(0.55))
                                    .frame(height: max(2, 34 * CGFloat(monitor.metrics.perCore[index])))
                            }
                            .frame(height: 34)
                            Text("\(index)")
                                .font(InkFont.mono(7.5))
                                .foregroundColor(InkColor.inkFaint)
                        }
                    }
                }
            }
        }
    }

    // MARK: 压测

    private var stressCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            InkSectionTitle(title: "性能压测", hint: "浮点循环，纯 CPU")
            HStack(spacing: 8) {
                Picker("时长", selection: $stressSeconds) {
                    Text("5 秒").tag(5)
                    Text("10 秒").tag(10)
                    Text("30 秒").tag(30)
                }
                .pickerStyle(.segmented)
            }
            HStack {
                InkTapButton(title: isStressing ? "压测中…" : "开始压测", icon: "flame", filled: true) {
                    guard !isStressing else { return }
                    isStressing = true
                    let seconds = stressSeconds
                    DispatchQueue.global(qos: .userInitiated).async {
                        let result = SystemStressTest.run(seconds: seconds)
                        DispatchQueue.main.async {
                            isStressing = false
                            stressResult = result
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            if let result = stressResult {
                KeyValueGrid(rows: [
                    ("耗时", String(format: "%.2f 秒", result.seconds)),
                    ("迭代次数", "\(result.iterations)"),
                    ("每秒运算", String(format: "%.0f", result.opsPerSecond)),
                    ("起始 / 峰值内存", String(format: "%.0f → %.0f MB", result.startResidentMB, result.peakResidentMB))
                ])
            } else {
                Text("压测会明显发热，结果只用于同机纵向对比，不是跑分。")
                    .font(InkFont.body(9.5))
                    .foregroundColor(InkColor.inkFaint)
            }
        }
        .inkCard()
    }

    // MARK: 历史

    private var historyCard: some View {
        FoldCard(title: "历史采样", subtitle: "\(monitor.samples.count) 条 · 存本机") {
            if monitor.samples.isEmpty {
                Text("开始采样后，这里会画出最近 240 秒的 CPU 与内存。")
                    .font(InkFont.body(10))
                    .foregroundColor(InkColor.inkFaint)
            } else {
                Text(monitor.historySummary)
                    .font(InkFont.body(9.5))
                    .foregroundColor(InkColor.inkFaint)
                sparkline(values: monitor.samples.map { $0.cpu }, color: InkColor.cinnabar)
                sparkline(values: monitor.samples.map { min(1, $0.residentMB / 2048) }, color: InkColor.gold)
                HStack(spacing: 10) {
                    Text("上图：CPU").font(InkFont.body(8.5)).foregroundColor(InkColor.cinnabar)
                    Text("下图：内存").font(InkFont.body(8.5)).foregroundColor(InkColor.gold)
                    Spacer(minLength: 0)
                    InkTapButton(title: "清空历史", icon: "trash") { monitor.clearHistory() }
                }
            }
        }
    }

    private func sparkline(values: [Double], color: Color) -> some View {
        GeometryReader { proxy in
            let count = max(2, values.count)
            Path { path in
                for (index, value) in values.enumerated() {
                    let x = proxy.size.width * CGFloat(index) / CGFloat(count - 1)
                    let y = proxy.size.height * (1 - CGFloat(max(0, min(1, value))))
                    if index == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
                }
            }
            .stroke(color.opacity(0.7), lineWidth: 1.2)
        }
        .frame(height: 40)
        .background(RoundedRectangle(cornerRadius: 6).fill(InkColor.paperDeep.opacity(0.3)))
    }
}

// MARK: - 网络与 DNS

final class NetworkToolModel: ObservableObject {
    @Published var host = "www.apple.com"
    @Published var dnsType: DNSQueryType = .a
    @Published var dnsResult: DNSResult?
    @Published var resolution: HostResolution?
    @Published var httpURL = "https://www.apple.com"
    @Published var httpMethod = "HEAD"
    @Published var httpResult: HTTPProbeResult?
    @Published var portText = "443"
    @Published var attempts = 4
    @Published var tcpResult: TCPProbeResult?
    @Published var isBusy = false
    @Published var errorMessage: String?

    func resolve() {
        let host = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty else { return }
        isBusy = true
        errorMessage = nil
        DispatchQueue.global(qos: .userInitiated).async {
            let result = NetworkDiagnostics.resolve(host: host)
            DispatchQueue.main.async {
                self.isBusy = false
                self.resolution = result
                if let error = result.error { self.errorMessage = error }
            }
        }
    }

    func queryDNS() {
        let host = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty else { return }
        isBusy = true
        errorMessage = nil
        let type = dnsType
        DispatchQueue.global(qos: .userInitiated).async {
            let result = DNSClient.query(name: host, type: type)
            DispatchQueue.main.async {
                self.isBusy = false
                self.dnsResult = result
                if let error = result.error { self.errorMessage = error }
            }
        }
    }

    func probeHTTP() {
        isBusy = true
        errorMessage = nil
        let url = httpURL.trimmingCharacters(in: .whitespacesAndNewlines)
        NetworkDiagnostics.httpProbe(urlString: url, method: httpMethod) { result in
            self.isBusy = false
            self.httpResult = result
            self.errorMessage = result.error
        }
    }

    func probeTCP() {
        isBusy = true
        errorMessage = nil
        let host = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let port = UInt16(portText.trimmingCharacters(in: .whitespaces)) else {
            isBusy = false
            errorMessage = "端口需要 1–65535 的数字。"
            return
        }
        NetworkDiagnostics.tcpProbe(host: host, port: port, attempts: attempts) { result in
            self.isBusy = false
            self.tcpResult = result
        }
    }
}

struct NetworkDiagnosticsView: View {
    @StateObject private var model = NetworkToolModel()

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 14) {
                FeatureHeader(seal: "网",
                              title: "网络与 DNS 诊断",
                              subtitle: "A/AAAA/CNAME/TXT/MX/NS 解析、IPv4/IPv6、HTTP 状态与耗时、TLS 证书链、TCP 延迟与丢包",
                              badge: "按需联网")
                StepGuideView(title: "不会自动联网", steps: [
                    "填域名后点「解析」或「查询 DNS」；不点就不发任何请求。",
                    "DNS 查询默认走 1.1.1.1 的 UDP 53，结果是当前网络下的真实响应。",
                    "HTTP 与 TCP 测试会连接目标站点；测 TLS 时会读取证书链并在本机解析。"
                ])

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "globe.asia.australia")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(InkColor.cinnabar)
                        Text("DNS / 主机解析")
                            .font(InkFont.heading(13.5))
                            .foregroundColor(InkColor.ink)
                        Spacer(minLength: 0)
                    }
                    TextField("域名，例如 www.apple.com", text: $model.host)
                        .font(InkFont.mono(10.5))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(7)
                        .background(RoundedRectangle(cornerRadius: 7).fill(InkColor.paperDeep.opacity(0.4)))
                    HStack(spacing: 8) {
                        Picker("类型", selection: $model.dnsType) {
                            ForEach(DNSQueryType.allCases) { type in
                                Text(type.rawValue).tag(type)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(InkColor.cinnabar)
                        Spacer(minLength: 0)
                        InkTapButton(title: "解析", icon: "network") { model.resolve() }
                        InkTapButton(title: "查询 DNS", icon: "magnifyingglass", filled: true) { model.queryDNS() }
                    }
                    if let resolution = model.resolution {
                        KeyValueGrid(rows: [
                            ("IPv4", resolution.v4.isEmpty ? "没有" : resolution.v4.joined(separator: ", ")),
                            ("IPv6", resolution.v6.isEmpty ? "没有" : resolution.v6.joined(separator: ", ")),
                            ("耗时", String(format: "%.1f ms", resolution.elapsedMS)),
                            ("反向解析", resolution.v4.first.flatMap { NetworkDiagnostics.reverseLookup(ip: $0) } ?? "—")
                        ])
                    }
                    if let dns = model.dnsResult {
                        if let error = dns.error {
                            InkNotice(level: .warning, text: error)
                        }
                        if !dns.answers.isEmpty {
                            ForEach(dns.answers) { answer in
                                HStack(alignment: .top, spacing: 6) {
                                    RiskPill(text: answer.type, color: InkColor.gold)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(answer.name)
                                            .font(InkFont.mono(8.5))
                                            .foregroundColor(InkColor.inkFaint)
                                            .lineLimit(1)
                                        Text(answer.value)
                                            .font(InkFont.mono(9.2))
                                            .foregroundColor(InkColor.ink)
                                            .fixedSize(horizontal: false, vertical: true)
                                            .textSelection(.enabled)
                                    }
                                    Spacer(minLength: 0)
                                    Text("TTL \(answer.ttl)")
                                        .font(InkFont.body(8))
                                        .foregroundColor(InkColor.inkFaint)
                                }
                                .padding(.vertical, 2)
                            }
                        }
                        Text("服务器 \(dns.server) · \(String(format: "%.1f", dns.elapsedMS)) ms")
                            .font(InkFont.body(8.5))
                            .foregroundColor(InkColor.inkFaint)
                    }
                }
                .inkCard()

                httpCard
                tcpCard

                if model.isBusy {
                    BusyStrip(text: "正在测试…")
                }
                if let error = model.errorMessage {
                    InkNotice(level: .danger, text: error)
                }

                GlossaryLink(detail: "A / AAAA / CNAME、TLS 证书链、丢包率…点开看")
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 26)
        }
    }

    private var httpCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "arrow.up.right.square")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(InkColor.cinnabar)
                Text("HTTP / HTTPS 与 TLS")
                    .font(InkFont.heading(13.5))
                    .foregroundColor(InkColor.ink)
                Spacer(minLength: 0)
            }
            TextField("https://example.com", text: $model.httpURL)
                .font(InkFont.mono(10.5))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(7)
                .background(RoundedRectangle(cornerRadius: 7).fill(InkColor.paperDeep.opacity(0.4)))
            HStack(spacing: 8) {
                Picker("方法", selection: $model.httpMethod) {
                    Text("HEAD").tag("HEAD")
                    Text("GET").tag("GET")
                }
                .pickerStyle(.segmented)
                InkTapButton(title: "测试", icon: "bolt", filled: true) { model.probeHTTP() }
            }
            if let result = model.httpResult {
                if let error = result.error {
                    InkNotice(level: .danger, text: error)
                }
                KeyValueGrid(rows: [
                    ("状态", result.status == 0 ? "—" : "\(result.status)"),
                    ("耗时", String(format: "%.0f ms", result.elapsedMS)),
                    ("内容类型", result.contentType.isEmpty ? "—" : result.contentType),
                    ("响应头", "\(result.headers.count) 条")
                ])
                if !result.tlsChain.isEmpty {
                    InkSectionTitle(title: "TLS 证书链", hint: "\(result.tlsChain.count) 张")
                    ForEach(result.tlsChain) { cert in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(cert.subject)
                                .font(InkFont.mono(8.8))
                                .foregroundColor(InkColor.ink)
                                .lineLimit(2)
                            Text("颁发者：\(cert.issuer)")
                                .font(InkFont.body(8.2))
                                .foregroundColor(InkColor.inkFaint)
                                .lineLimit(2)
                            Text("到期：\(Humanize.shortDate(cert.notAfter ?? Date()))" + (cert.isExpired ? "（已过期）" : ""))
                                .font(InkFont.body(8.2))
                                .foregroundColor(cert.isExpired ? InkColor.cinnabar : InkColor.jade)
                        }
                        .padding(.vertical, 3)
                    }
                }
                if !result.headers.isEmpty {
                    FoldCard(title: "响应头", subtitle: "\(result.headers.count) 条", initiallyExpanded: false) {
                        ForEach(result.headers.indices, id: \.self) { index in
                            HStack(alignment: .top, spacing: 6) {
                                Text(result.headers[index].0)
                                    .font(InkFont.mono(8.2))
                                    .foregroundColor(InkColor.cinnabar)
                                    .frame(width: 120, alignment: .leading)
                                Text(result.headers[index].1)
                                    .font(InkFont.mono(8.2))
                                    .foregroundColor(InkColor.inkSoft)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
        }
        .inkCard()
    }

    private var tcpCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "timer")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(InkColor.cinnabar)
                Text("TCP 延迟与丢包")
                    .font(InkFont.heading(13.5))
                    .foregroundColor(InkColor.ink)
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                TextField("端口", text: $model.portText)
                    .font(InkFont.mono(10.5))
                    .keyboardType(.numberPad)
                    .padding(7)
                    .frame(width: 80)
                    .background(RoundedRectangle(cornerRadius: 7).fill(InkColor.paperDeep.opacity(0.4)))
                Stepper("次数 \(model.attempts)", value: $model.attempts, in: 1...10)
                    .font(InkFont.body(9.5))
                    .foregroundColor(InkColor.inkSoft)
                Spacer(minLength: 0)
                InkTapButton(title: "开始探测", icon: "waveform.path.ecg", filled: true) { model.probeTCP() }
            }
            if let result = model.tcpResult {
                FactStrip(items: [
                    ("平均", String(format: "%.0f ms", result.average)),
                    ("最小", String(format: "%.0f ms", result.minimum)),
                    ("丢包", String(format: "%.0f%%", result.loss * 100))
                ])
                Text("成功 \(result.successCount)/\(result.attempts) 次 · 目标 \(result.host):\(result.port)")
                    .font(InkFont.body(9))
                    .foregroundColor(InkColor.inkFaint)
                Text(result.latencies.map { String(format: "%.0f", $0) }.joined(separator: " · ") + " ms")
                    .font(InkFont.mono(8.8))
                    .foregroundColor(InkColor.inkSoft)
            }
        }
        .inkCard()
    }
}
