import SwiftUI

// MARK: - 视图模型

final class SigningCenterModel: ObservableObject {
    @Published var assets: [SigningAsset] = []
    @Published var password = ""
    @Published var udid = ""
    @Published var selected = Set<UUID>()
    @Published var isBusy = false
    @Published var message: String?

    func add(urls: [URL]) {
        isBusy = true
        let pwd = password
        DispatchQueue.global(qos: .userInitiated).async {
            var newAssets: [SigningAsset] = []
            for url in urls {
                let ext = url.pathExtension.lowercased()
                if ext == "mobileprovision" || ext == "provisionprofile" {
                    if let asset = SigningCenter.asset(fromProfile: url) {
                        newAssets.append(asset)
                    }
                } else if ext == "p12" || ext == "pfx" {
                    newAssets.append(SigningCenter.asset(fromP12: url, password: pwd))
                }
            }
            DispatchQueue.main.async {
                self.isBusy = false
                if newAssets.isEmpty {
                    self.message = "没有识别出描述文件或 p12。支持 .mobileprovision / .provisionprofile / .p12 / .pfx。"
                    return
                }
                self.assets.append(contentsOf: newAssets)
                for asset in newAssets { self.selected.insert(asset.id) }
            }
        }
    }

    func loadSamples() {
        guard let profileURL = SampleLibrary.profile, let p12URL = SampleLibrary.p12 else {
            message = "内置示例缺失。"
            return
        }
        isBusy = true
        DispatchQueue.global(qos: .userInitiated).async {
            var newAssets: [SigningAsset] = []
            if let profile = SigningCenter.asset(fromProfile: profileURL) { newAssets.append(profile) }
            newAssets.append(SigningCenter.asset(fromP12: p12URL, password: SampleLibrary.sampleP12Password))
            DispatchQueue.main.async {
                self.isBusy = false
                self.assets.append(contentsOf: newAssets)
                for asset in newAssets { self.selected.insert(asset.id) }
            }
        }
    }

    func remove(_ asset: SigningAsset) {
        assets.removeAll { $0.id == asset.id }
        selected.remove(asset.id)
    }

    func clear() {
        assets = []
        selected = []
        message = nil
    }

    func toggle(_ asset: SigningAsset) {
        if selected.contains(asset.id) {
            selected.remove(asset.id)
        } else {
            selected.insert(asset.id)
        }
    }

    func deviceStatus(_ asset: SigningAsset) -> Bool? {
        let trimmed = udid.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard asset.kind == .profile, !trimmed.isEmpty else { return nil }
        if asset.provisionsAllDevices { return true }
        if asset.devices.isEmpty { return nil }
        return asset.devices.contains { $0.uppercased() == trimmed }
    }
}

// MARK: - 页面

struct SigningCenterView: View {
    @StateObject private var model = SigningCenterModel()

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 14) {
                FeatureHeader(seal: "签",
                              title: "iOS 签名管理中心",
                              subtitle: "证书有效期倒计时、描述文件与 Bundle ID 核对、UDID 授权检查、多份签名并排对比",
                              badge: "多份对比")
                StepGuideView(title: "签名材料怎么看", steps: [
                    "一次导入多份描述文件与 p12；p12 需要密码，填在下面，导入时统一使用。",
                    "勾选两到三份想对比的材料，看下方的并排表。",
                    "填一个设备 UDID，能直接看出每份描述文件是否包含这台设备。"
                ], footNote: "p12 只在本机内存里用 Security 框架解析，不上传；密码也不会被保存。")

                HStack(spacing: 8) {
                    TextField("p12 密码（可选）", text: $model.password)
                        .font(InkFont.body(11))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(InkColor.paperRaised)
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(InkColor.lineFaint, lineWidth: 0.8)))
                }

                HStack(spacing: 8) {
                    SampleButton(title: "加载示例签名", subtitle: "描述文件 + p12（密码 inkdev）") {
                        model.password = SampleLibrary.sampleP12Password
                        model.loadSamples()
                    }
                    Spacer(minLength: 0)
                    MultiFileImportButton(label: "导入多份") { urls in
                        model.add(urls: urls)
                    }
                }

                if model.isBusy {
                    BusyStrip(text: "正在解析签名材料…")
                }
                if let message = model.message {
                    InkNotice(level: .warning, text: message)
                }

                if model.assets.isEmpty {
                    InkEmptyState(icon: "checkmark.seal", title: "还没有签名材料",
                                  message: "导入 .mobileprovision / .p12，或用示例体验多份对比。")
                } else {
                    materialsCard
                    udidCard
                    if selectedAssets.count >= 2 {
                        compareCard
                    } else {
                        InkNotice(level: .info, text: "再勾选一份材料就能并排对比（当前 \(selectedAssets.count) 份）。")
                    }
                }

                GlossaryLink(detail: "Provisioning Profile、p12、UDID、通配符 App ID…点开看")
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 26)
        }
    }

    private var selectedAssets: [SigningAsset] {
        model.assets.filter { model.selected.contains($0.id) }
    }

    private var materialsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            InkSectionTitle(title: "签名材料", hint: "\(model.assets.count) 份")
            ForEach(model.assets) { asset in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 7) {
                        Button {
                            model.toggle(asset)
                        } label: {
                            Image(systemName: model.selected.contains(asset.id) ? "checkmark.square.fill" : "square")
                                .font(.system(size: 15))
                                .foregroundColor(model.selected.contains(asset.id) ? InkColor.cinnabar : InkColor.inkFaint)
                        }
                        .buttonStyle(.plain)
                        InkBadge(text: asset.kind.rawValue, color: asset.kind == .profile ? InkColor.gold : InkColor.inkSoft)
                        Text(asset.displayName)
                            .font(InkFont.label(11.5))
                            .foregroundColor(InkColor.ink)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        expiryPill(asset)
                        Button {
                            model.remove(asset)
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 10))
                                .foregroundColor(InkColor.inkFaint)
                        }
                        .buttonStyle(.plain)
                    }
                    Text(asset.fileName)
                        .font(InkFont.mono(8.5))
                        .foregroundColor(InkColor.inkFaint)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        Text("Team \(asset.teamName)")
                        Text("·")
                        Text(asset.kind == .profile ? asset.applicationIdentifier : "\(asset.certificates.count) 张证书")
                        Spacer(minLength: 0)
                        if asset.kind == .profile {
                            Text("\(asset.deviceCount) 台设备")
                        }
                    }
                    .font(InkFont.body(8.8))
                    .foregroundColor(InkColor.inkFaint)
                    .lineLimit(1)

                    ForEach(SigningCenter.warnings(for: asset), id: \.self) { warning in
                        Text("· " + warning)
                            .font(InkFont.body(9))
                            .foregroundColor(InkColor.ochre)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 6)
                if asset.id != model.assets.last?.id { InkDivider() }
            }
        }
        .inkCard()
    }

    private func expiryPill(_ asset: SigningAsset) -> some View {
        let color: Color
        if asset.isExpired {
            color = InkColor.cinnabar
        } else if let days = asset.daysLeft, days <= 30 {
            color = InkColor.ochre
        } else {
            color = InkColor.jade
        }
        return RiskPill(text: asset.isExpired ? "已过期" : "\(asset.daysLeft ?? 0) 天", color: color)
    }

    private var udidCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            InkSectionTitle(title: "设备授权检查", hint: "填 UDID 即时核对")
            TextField("设备 UDID（40 位十六进制或 8-16 格式）", text: $model.udid)
                .font(InkFont.mono(10.5))
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 8).fill(InkColor.paperDeep.opacity(0.4)))
            if model.udid.trimmingCharacters(in: .whitespaces).isEmpty {
                Text("在「访达 → 设备信息」或 Xcode → Devices 里可以看到 UDID。")
                    .font(InkFont.body(9.3))
                    .foregroundColor(InkColor.inkFaint)
            } else {
                ForEach(model.assets.filter { $0.kind == .profile }) { asset in
                    HStack(spacing: 6) {
                        Text(asset.displayName)
                            .font(InkFont.body(9.8))
                            .foregroundColor(InkColor.inkSoft)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        if let status = model.deviceStatus(asset) {
                            RiskPill(text: status ? "包含该设备" : "不包含", color: status ? InkColor.jade : InkColor.cinnabar)
                        } else {
                            RiskPill(text: "无法判断", color: InkColor.inkFaint)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .inkCard()
    }

    private var compareCard: some View {
        VStack(alignment: .leading, spacing: 9) {
            InkSectionTitle(title: "并排对比", hint: "\(selectedAssets.count) 份")
            ScrollView(.horizontal, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top, spacing: 0) {
                        Text("项目")
                            .font(InkFont.label(9.5))
                            .foregroundColor(InkColor.inkFaint)
                            .frame(width: 86, alignment: .leading)
                        ForEach(selectedAssets) { asset in
                            Text(asset.kind == .profile ? "描述文件" : "P12")
                                .font(InkFont.label(9.5))
                                .foregroundColor(InkColor.ink)
                                .frame(width: 132, alignment: .leading)
                        }
                    }
                    .padding(.vertical, 5)
                    InkDivider()
                    ForEach(SigningCenter.compare(selectedAssets)) { row in
                        HStack(alignment: .top, spacing: 0) {
                            Text(row.label)
                                .font(InkFont.body(9))
                                .foregroundColor(InkColor.inkFaint)
                                .frame(width: 86, alignment: .leading)
                            ForEach(row.values.indices, id: \.self) { index in
                                Text(row.values[index])
                                    .font(InkFont.body(9))
                                    .foregroundColor(row.highlight ? InkColor.cinnabar : InkColor.inkSoft)
                                    .frame(width: 132, alignment: .leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(.vertical, 4)
                        InkDivider()
                    }
                }
            }
        }
        .inkCard()
    }
}
