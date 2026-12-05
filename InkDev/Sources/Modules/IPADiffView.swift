import SwiftUI

// MARK: - 视图模型

final class IPADiffModel: ObservableObject {
    @Published var leftURL: URL?
    @Published var rightURL: URL?
    @Published var report: IPADiffReport?
    @Published var isBusy = false
    @Published var errorMessage: String?

    func setLeft(_ url: URL) {
        leftURL = url
        report = nil
    }

    func setRight(_ url: URL) {
        rightURL = url
        report = nil
    }

    func compare() {
        guard let left = leftURL, let right = rightURL else {
            errorMessage = "左右两个包都要先选好。"
            return
        }
        isBusy = true
        errorMessage = nil
        DispatchQueue.global(qos: .userInitiated).async {
            let result = IPADiffer.compare(leftURL: left, rightURL: right)
            DispatchQueue.main.async {
                self.isBusy = false
                if let report = result.report {
                    self.report = report
                } else {
                    self.errorMessage = result.error ?? "对比失败。"
                }
            }
        }
    }

    func loadSamples() {
        guard let old = SampleLibrary.ipa, let new = SampleLibrary.ipaV2 else {
            errorMessage = "内置对比示例缺失。"
            return
        }
        leftURL = old
        rightURL = new
        compare()
    }

    func clear() {
        leftURL = nil
        rightURL = nil
        report = nil
        errorMessage = nil
    }
}

// MARK: - 页面

struct IPADiffView: View {
    @StateObject private var model = IPADiffModel()

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 14) {
                FeatureHeader(seal: "较",
                              title: "IPA 双包版本对比",
                              subtitle: "并排看 Bundle / 版本、Framework 增减、权限变化、文件增删与体积、签名与 UUID",
                              badge: "差分")
                StepGuideView(title: "对比什么", steps: [
                    "左边放旧版，右边放新版；两个包都只在本机解析。",
                    "先看「需要注意」：Bundle ID、版本号、高敏感权限、加密状态会直接影响结论。",
                    "再看文件差异：新增的 dylib / framework 往往就是这次升级的重点。"
                ])

                HStack(spacing: 10) {
                    slot(title: "左 · 旧版", url: model.leftURL, accent: InkColor.inkSoft) { url in
                        model.setLeft(url)
                    }
                    slot(title: "右 · 新版", url: model.rightURL, accent: InkColor.cinnabar) { url in
                        model.setRight(url)
                    }
                }

                HStack(spacing: 8) {
                    SampleButton(title: "用示例对比", subtitle: "1.0 → 2.0，含新增框架与权限") {
                        model.loadSamples()
                    }
                    Spacer(minLength: 0)
                    InkTapButton(title: model.isBusy ? "对比中…" : "开始对比", icon: "arrow.left.arrow.right", filled: true) {
                        model.compare()
                    }
                }

                if model.isBusy {
                    BusyStrip(text: "正在分别解析两个包并做差集…")
                }
                if let error = model.errorMessage {
                    InkNotice(level: .danger, text: error)
                }

                if let report = model.report {
                    reportBody(report)
                }

                GlossaryLink(detail: "UUID、Entitlements、Framework、SC_Info…点开看解释")
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 26)
        }
    }

    private static func fileSize(of url: URL) -> Int {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes?[.size] as? Int) ?? 0
    }

    private func slot(title: String, url: URL?, accent: Color, onPick: @escaping (URL) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(InkFont.label(10.5))
                .foregroundColor(InkColor.inkFaint)
            if let url = url {
                HStack(spacing: 5) {
                    Image(systemName: "shippingbox")
                        .font(.system(size: 12))
                        .foregroundColor(accent)
                    Text(url.lastPathComponent)
                        .font(InkFont.mono(9.2))
                        .foregroundColor(InkColor.ink)
                        .lineLimit(2)
                        .truncationMode(.middle)
                }
                Text(Humanize.bytes(Int64(IPADiffView.fileSize(of: url))))
                    .font(InkFont.body(8.8))
                    .foregroundColor(InkColor.inkFaint)
            } else {
                Text("还没选")
                    .font(InkFont.body(10))
                    .foregroundColor(InkColor.inkFaint)
                    .padding(.vertical, 8)
            }
            FileImportButton(kind: .ipa, label: "选择 .ipa", systemImage: "plus", accent: accent) { picked in
                onPick(picked)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 11)
                .fill(InkColor.paperRaised)
                .overlay(RoundedRectangle(cornerRadius: 11).stroke(accent.opacity(0.25), lineWidth: 0.8))
        )
    }

    // MARK: 报告

    private func reportBody(_ report: IPADiffReport) -> some View {
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                SealStamp(text: "差", size: 36)
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(report.leftVersion) → \(report.rightVersion)")
                        .font(InkFont.heading(17))
                        .foregroundColor(InkColor.ink)
                    Text("\(report.leftName) ↔ \(report.rightName)")
                        .font(InkFont.mono(8.8))
                        .foregroundColor(InkColor.inkFaint)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 2) {
                    Text((report.sizeDelta >= 0 ? "+" : "") + Humanize.bytes(Int64(report.sizeDelta)))
                        .font(InkFont.heading(15))
                        .foregroundColor(report.sizeDelta >= 0 ? InkColor.ochre : InkColor.jade)
                    Text("包体积变化")
                        .font(InkFont.body(8.8))
                        .foregroundColor(InkColor.inkFaint)
                }
            }
            FactStrip(items: [
                ("新增文件", "\(report.addedFileCount)"),
                ("移除文件", "\(report.removedFileCount)"),
                ("大小变化", "\(report.changedFileCount)")
            ])
        }
        .inkCard()

        if !report.warnings.isEmpty {
            VStack(alignment: .leading, spacing: 7) {
                InkSectionTitle(title: "需要注意", hint: "\(report.warnings.count) 条")
                ForEach(report.warnings, id: \.self) { warning in
                    InkNotice(level: .warning, text: warning)
                }
            }
            .inkCard()
        }

        diffSection("基本信息", report.appRows)
        if !report.frameworkRows.isEmpty { diffSection("Framework 增减", report.frameworkRows) }
        if !report.entitlementRows.isEmpty { diffSection("权限变化", report.entitlementRows) }
        diffSection("签名与二进制", report.signatureRows)
        diffSection("体积与架构", report.binaryRows)

        FoldCard(title: "文件差异", subtitle: "\(report.fileRows.count) 条（最多显示 120）", initiallyExpanded: false) {
            if report.fileRows.isEmpty {
                Text("两边的文件列表完全一致。")
                    .font(InkFont.body(10.5))
                    .foregroundColor(InkColor.inkFaint)
            } else {
                ForEach(report.fileRows.prefix(120)) { row in
                    HStack(alignment: .top, spacing: 6) {
                        changePill(row.change)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(row.path)
                                .font(InkFont.mono(8.8))
                                .foregroundColor(InkColor.inkSoft)
                                .lineLimit(2)
                            Text(sizePair(row))
                                .font(InkFont.body(8.5))
                                .foregroundColor(InkColor.inkFaint)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 3)
                }
            }
        }

        HStack(spacing: 8) {
            InkTapButton(title: "归档到报告中心", icon: "tray.and.arrow.down") {
                ReportCenter.save(kind: .config,
                                  title: "IPA 双包对比 · \(report.rightVersion)",
                                  summary: "新增 \(report.addedFileCount) 个文件，体积变化 \(Humanize.bytes(Int64(report.sizeDelta)))",
                                  markdown: report.markdown,
                                  sourceName: report.rightName)
            }
            InkTapButton(title: "导出 Markdown", icon: "square.and.arrow.up") {
                _ = FileStore.writeExport(name: "IPA双包对比.md", text: report.markdown)
            }
            Spacer(minLength: 0)
        }
    }

    private func diffSection(_ title: String, _ rows: [IPADiffRow]) -> some View {
        FoldCard(title: title, subtitle: "\(rows.count) 行", initiallyExpanded: title == "权限变化") {
            ForEach(rows) { row in
                HStack(alignment: .top, spacing: 6) {
                    changePill(row.change)
                    Text(row.label)
                        .font(InkFont.body(9.8))
                        .foregroundColor(InkColor.inkSoft)
                        .frame(width: 96, alignment: .leading)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(row.left)
                            .font(InkFont.mono(8.8))
                            .foregroundColor(InkColor.inkFaint)
                            .lineLimit(2)
                        Text("→ " + row.right)
                            .font(InkFont.mono(8.8))
                            .foregroundColor(row.change == .same ? InkColor.inkFaint : InkColor.ink)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 3)
            }
        }
    }

    private func changePill(_ change: DiffChange) -> some View {
        let color: Color
        switch change {
        case .added: color = InkColor.jade
        case .removed: color = InkColor.cinnabar
        case .changed: color = InkColor.ochre
        case .same: color = InkColor.inkFaint
        }
        return RiskPill(text: change.rawValue, color: color)
    }

    private func sizePair(_ row: IPADiffFileRow) -> String {
        let left = row.leftSize.map { Humanize.byteString(UInt64($0)) } ?? "—"
        let right = row.rightSize.map { Humanize.byteString(UInt64($0)) } ?? "—"
        return left + "  →  " + right
    }
}
