import SwiftUI

// MARK: - 视图模型

final class SecurityScanModel: ObservableObject {
    @Published var report: SecurityReport?
    @Published var analysisName = ""
    @Published var isBusy = false
    @Published var errorMessage: String?
    @Published var statusText = ""

    func scan(url: URL) {
        isBusy = true
        errorMessage = nil
        statusText = "正在解包、提取字符串并做多维证据分析…"
        DispatchQueue.global(qos: .userInitiated).async {
            let result = IPAAnalyzer.analyze(url: url)
            guard let analysis = result.analysis else {
                DispatchQueue.main.async {
                    self.isBusy = false
                    self.statusText = ""
                    self.errorMessage = result.error ?? "解析失败。"
                }
                return
            }
            guard let data = FileStore.data(url), let archive = ZipArchive(data: data) else {
                DispatchQueue.main.async {
                    self.isBusy = false
                    self.statusText = ""
                    self.errorMessage = "能解析 Info.plist，但 ZIP 中央目录读取失败。"
                }
                return
            }
            let report = SecurityScanner.scan(analysis: analysis, archive: archive)
            DispatchQueue.main.async {
                self.isBusy = false
                self.statusText = ""
                self.report = report
                self.analysisName = analysis.fileName
            }
        }
    }

    func scanExisting(analysis: IPAAnalysis, archive: ZipArchive) {
        isBusy = true
        errorMessage = nil
        statusText = "正在用已导入的包做安全扫描…"
        DispatchQueue.global(qos: .userInitiated).async {
            let report = SecurityScanner.scan(analysis: analysis, archive: archive)
            DispatchQueue.main.async {
                self.isBusy = false
                self.statusText = ""
                self.report = report
                self.analysisName = analysis.fileName
            }
        }
    }

    func loadSample() {
        guard let url = SampleLibrary.ipa else {
            errorMessage = "内置示例缺失。"
            return
        }
        scan(url: url)
    }

    func clear() {
        report = nil
        errorMessage = nil
        statusText = ""
        analysisName = ""
    }
}

// MARK: - 页面

struct SecurityScanView: View {
    @ObservedObject var ipaModel: IPAViewModel
    @StateObject private var model = SecurityScanModel()
    @State private var archived = false

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 14) {
                FeatureHeader(seal: "扫",
                              title: "IPA 深度安全扫描",
                              subtitle: "敏感 API、硬编码地址、异常权限、注入痕迹，四条证据线一起看，避免只凭一个符号就下结论",
                              badge: "证据分级")
                StepGuideView(title: "怎么读这份扫描", steps: [
                    "先看综合评分与维度条：它只表示「值得核实」的密度，不是恶意概率。",
                    "点开每条发现看证据：出现在主程序还是第三方 SDK、置信度多少、上下文是什么。",
                    "把硬编码地址与你认识的服务器对一遍；钥匙串 + 明文 HTTP + 陌生域名同时出现才值得警惕。"
                ], footNote: "所有字符串提取与规则匹配都在本机完成，不上传 IPA、不上传任何二进制。")

                HStack(spacing: 8) {
                    SampleButton(title: "扫描示例 IPA", subtitle: "含钥匙串、剪贴板与明文地址") {
                        archived = false
                        model.loadSample()
                    }
                    Spacer(minLength: 0)
                    FileImportButton(kind: .ipa, label: "选择 .ipa") { url in
                        archived = false
                        model.scan(url: url)
                    }
                }

                if let analysis = ipaModel.analysis, let archive = ipaModel.archive {
                    Button {
                        archived = false
                        model.scanExisting(analysis: analysis, archive: archive)
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 11.5, weight: .semibold))
                            Text("扫描「单包」里已导入的 \(analysis.app.displayName)")
                                .font(InkFont.label(11.5))
                                .lineLimit(1)
                        }
                        .foregroundColor(InkColor.gold)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 9)
                                .fill(InkColor.gold.opacity(0.08))
                                .overlay(RoundedRectangle(cornerRadius: 9)
                                    .stroke(InkColor.gold.opacity(0.30), lineWidth: 0.8))
                        )
                    }
                    .buttonStyle(.plain)
                }

                if model.isBusy {
                    BusyStrip(text: model.statusText)
                }
                if let error = model.errorMessage {
                    InkNotice(level: .danger, text: error)
                }

                if let report = model.report {
                    reportBody(report)
                } else if !model.isBusy {
                    introCard
                }

                GlossaryLink(detail: "get-task-allow、私有 API、Substrate、置信度…点开看人话")
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 26)
        }
    }

    private var introCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            InkSectionTitle(title: "扫描器看什么", hint: "四类证据")
            introRow("hand.raised", "敏感能力", "钥匙串、剪贴板、相机、定位、通讯录；单独出现多为正常功能。")
            introRow("network", "网络外联", "硬编码 URL / IP / 域名，是否用明文 HTTP。")
            introRow("ant", "反调试与注入", "ptrace、Substrate、Frida、fishhook；与私有 API 同时出现才升级。")
            introRow("checkmark.seal", "权限异常", "get-task-allow、platform-application、关闭库校验等高危声明。")
            InkNotice(level: .info, text: "结论采用「证据 + 置信度 + 上下文」分级，不会仅凭某个常见 API 判定恶意。")
        }
        .inkCard()
    }

    private func introRow(_ icon: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(InkColor.cinnabar)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(InkFont.label(12)).foregroundColor(InkColor.ink)
                Text(detail).font(InkFont.body(10.8)).foregroundColor(InkColor.inkFaint)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: 报告

    @ViewBuilder
    private func reportBody(_ report: SecurityReport) -> some View {
        SecurityScoreCard(report: report)

        VStack(alignment: .leading, spacing: 10) {
            InkSectionTitle(title: "维度概览", hint: "越高越值得核实")
            ForEach(report.dimensions) { dimension in
                HStack(spacing: 9) {
                    Image(systemName: dimension.icon)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(dimensionColor(dimension.level))
                        .frame(width: 18)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(dimension.name)
                                .font(InkFont.label(11.5))
                                .foregroundColor(InkColor.ink)
                            Spacer(minLength: 0)
                            Text("\(dimension.score)")
                                .font(InkFont.mono(10))
                                .foregroundColor(dimensionColor(dimension.level))
                        }
                        GeometryReader { proxy in
                            ZStack(alignment: .leading) {
                                Capsule().fill(InkColor.lineFaint.opacity(0.6))
                                Capsule()
                                    .fill(dimensionColor(dimension.level).opacity(0.75))
                                    .frame(width: max(2, proxy.size.width * CGFloat(dimension.score) / 100))
                            }
                        }
                        .frame(height: 5)
                        Text(dimension.detail)
                            .font(InkFont.body(9.3))
                            .foregroundColor(InkColor.inkFaint)
                            .lineLimit(2)
                    }
                }
                .padding(.vertical, 3)
            }
        }
        .inkCard()

        if report.sortedFindings.isEmpty {
            InkNotice(level: .success, text: "没有发现需要核实的证据：没有硬编码地址、没有异常权限、没有注入或反调试痕迹。")
        } else {
            VStack(alignment: .leading, spacing: 10) {
                InkSectionTitle(title: "发现与证据", hint: "\(report.findings.count) 条")
                ForEach(report.sortedFindings) { finding in
                    SecurityFindingCard(finding: finding)
                }
            }
        }

        if !report.urls.isEmpty || !report.ipAddresses.isEmpty || !report.domains.isEmpty {
            FoldCard(title: "硬编码地址", subtitle: "\(report.urls.count) URL · \(report.ipAddresses.count) IP · \(report.domains.count) 域名", initiallyExpanded: !report.urls.isEmpty) {
                if !report.urls.isEmpty {
                    Text("URL").font(InkFont.label(10.5)).foregroundColor(InkColor.cinnabar)
                    ForEach(report.urls, id: \.self) { url in
                        Text(url)
                            .font(InkFont.mono(9.3))
                            .foregroundColor(url.hasPrefix("http://") ? InkColor.ochre : InkColor.inkSoft)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if !report.ipAddresses.isEmpty {
                    Text("IP").font(InkFont.label(10.5)).foregroundColor(InkColor.cinnabar).padding(.top, 5)
                    Text(report.ipAddresses.joined(separator: "  ·  "))
                        .font(InkFont.mono(9.3))
                        .foregroundColor(InkColor.inkSoft)
                        .textSelection(.enabled)
                }
                if !report.domains.isEmpty {
                    Text("域名").font(InkFont.label(10.5)).foregroundColor(InkColor.cinnabar).padding(.top, 5)
                    Text(report.domains.joined(separator: "  ·  "))
                        .font(InkFont.mono(9.3))
                        .foregroundColor(InkColor.inkFaint)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }

        if !report.notes.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                InkSectionTitle(title: "扫描备注")
                ForEach(report.notes, id: \.self) { note in
                    InkNotice(level: .info, text: note)
                }
            }
            .inkCard()
        }

        HStack(spacing: 8) {
            InkTapButton(title: archived ? "已归档" : "归档到报告中心", icon: archived ? "checkmark" : "tray.and.arrow.down", filled: true) {
                guard !archived else { return }
                ReportCenter.save(kind: .security,
                                  title: "IPA 安全扫描 · \(report.fileName)",
                                  summary: report.headline,
                                  markdown: report.markdown(),
                                  sourceName: report.fileName)
                archived = true
            }
            InkTapButton(title: "导出 HTML", icon: "square.and.arrow.up") {
                let markdown = report.markdown()
                _ = FileStore.writeExport(name: "IPA安全扫描.html",
                                          text: ReportCenter.htmlDocument(title: "IPA 安全扫描 · \(report.fileName)",
                                                                          markdown: markdown))
            }
            Spacer(minLength: 0)
        }

        Button {
            let prompt = securityAIPrompt(report)
            AIInbox.shared.send(title: "IPA 安全扫描 · \(report.fileName)", prompt: prompt)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.system(size: 11, weight: .semibold))
                Text("交给 AI 进一步解读")
                    .font(InkFont.label(11.5))
            }
            .foregroundColor(InkColor.gold)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 9).fill(InkColor.gold.opacity(0.07))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(InkColor.gold.opacity(0.30), lineWidth: 0.8)))
        }
        .buttonStyle(.plain)
    }

    private func securityAIPrompt(_ report: SecurityReport) -> String {
        var lines: [String] = []
        lines.append("请用简体中文审阅下面这份 iOS IPA 静态安全扫描结果，指出最值得核实的 3 条，并说明如何进一步验证（不要下「恶意」定论）。")
        lines.append("")
        lines.append("包：\(report.fileName) · 评分 \(report.score)/100 · \(report.headline)")
        for finding in report.sortedFindings.prefix(12) {
            lines.append("- [\(finding.severity.title)] \(finding.title)（置信度 \(finding.confidence)%）：\(finding.summary)")
            for evidence in finding.evidences.prefix(2) {
                lines.append("  证据（\(evidence.location)）：\(evidence.snippet)")
            }
        }
        if !report.urls.isEmpty {
            lines.append("硬编码 URL：\(report.urls.prefix(10).joined(separator: ", "))")
        }
        return lines.joined(separator: "\n")
    }

    private func dimensionColor(_ level: SecuritySeverity) -> Color {
        switch level {
        case .high: return InkColor.cinnabar
        case .medium: return InkColor.ochre
        case .low: return InkColor.gold
        case .info: return InkColor.jade
        }
    }
}

// MARK: - 评分卡

struct SecurityScoreCard: View {
    let report: SecurityReport

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 14) {
                ZStack {
                    Circle()
                        .stroke(InkColor.lineFaint.opacity(0.7), lineWidth: 8)
                    Circle()
                        .trim(from: 0, to: CGFloat(report.score) / 100)
                        .stroke(gradeColor, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Text("\(report.score)")
                            .font(InkFont.heading(24))
                            .foregroundColor(InkColor.ink)
                        Text("分")
                            .font(InkFont.body(9))
                            .foregroundColor(InkColor.inkFaint)
                    }
                }
                .frame(width: 82, height: 82)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text("\(report.grade) 级")
                            .font(InkFont.heading(18))
                            .foregroundColor(gradeColor)
                        InkBadge(text: report.headline, color: gradeColor)
                    }
                    Text(report.fileName)
                        .font(InkFont.mono(9.5))
                        .foregroundColor(InkColor.inkFaint)
                        .lineLimit(1)
                    Text("扫描 \(report.scannedBinaries) 个二进制 · \(report.totalStrings) 条字符串")
                        .font(InkFont.body(9.5))
                        .foregroundColor(InkColor.inkFaint)
                }
                Spacer(minLength: 0)
            }

            FactStrip(items: [
                ("高关注", "\(report.highCount)"),
                ("中关注", "\(report.mediumCount)"),
                ("权限项", "\(report.entitlementsReviewed)")
            ])

            Text("评分只反映「证据密度」，不是恶意判定；A 级也可能有正常的上报地址，D 级也可能只是加固过的工具。")
                .font(InkFont.body(9.3))
                .foregroundColor(InkColor.inkFaint)
                .fixedSize(horizontal: false, vertical: true)
        }
        .inkCard()
    }

    private var gradeColor: Color {
        switch report.grade {
        case "A": return InkColor.jade
        case "B": return InkColor.gold
        case "C": return InkColor.ochre
        default: return InkColor.cinnabar
        }
    }
}

// MARK: - 发现卡片

struct SecurityFindingCard: View {
    let finding: SecurityFinding
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) { expanded.toggle() }
            } label: {
                HStack(alignment: .top, spacing: 8) {
                    RiskPill(text: finding.severity.title, color: severityColor)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(finding.title)
                            .font(InkFont.label(12))
                            .foregroundColor(InkColor.ink)
                            .fixedSize(horizontal: false, vertical: true)
                            .multilineTextAlignment(.leading)
                        HStack(spacing: 6) {
                            Text(finding.category)
                                .font(InkFont.body(9.2))
                                .foregroundColor(InkColor.inkFaint)
                            Text("置信度 \(finding.confidence)%")
                                .font(InkFont.mono(8.8))
                                .foregroundColor(severityColor)
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(InkColor.inkFaint)
                }
            }
            .buttonStyle(.plain)

            if expanded {
                Text(finding.summary)
                    .font(InkFont.body(10.8))
                    .foregroundColor(InkColor.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
                Text("建议：" + finding.advice)
                    .font(InkFont.body(10.5))
                    .foregroundColor(InkColor.gold)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(finding.evidences) { evidence in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(evidence.location)
                            .font(InkFont.label(9.2))
                            .foregroundColor(InkColor.cinnabar)
                        Text(evidence.snippet)
                            .font(InkFont.mono(9))
                            .foregroundColor(InkColor.inkSoft)
                            .textSelection(.enabled)
                            .lineLimit(3)
                        Text(evidence.note)
                            .font(InkFont.body(8.8))
                            .foregroundColor(InkColor.inkFaint)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 7).fill(InkColor.paperDeep.opacity(0.4)))
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(InkColor.paperRaised)
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(severityColor.opacity(0.22), lineWidth: 0.8))
        )
    }

    private var severityColor: Color {
        switch finding.severity {
        case .high: return InkColor.cinnabar
        case .medium: return InkColor.ochre
        case .low: return InkColor.gold
        case .info: return InkColor.jade
        }
    }
}
