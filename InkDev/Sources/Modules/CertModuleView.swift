import SwiftUI

// MARK: - 视图模型

final class CertViewModel: ObservableObject {
    @Published var profile: ProvisioningProfile?
    @Published var profileError: String?
    @Published var p12: P12Inspection?
    @Published var p12Error: String?
    @Published var password = ""
    @Published var isBusy = false
    @Published var status = ""

    func loadProfile(url: URL) {
        isBusy = true
        profileError = nil
        DispatchQueue.global(qos: .userInitiated).async {
            guard let data = FileStore.data(url) else {
                DispatchQueue.main.async {
                    self.isBusy = false
                    self.profileError = "读不到文件。"
                }
                return
            }
            let parsed = ProvisioningParser.parse(data: data, fileName: url.lastPathComponent)
            DispatchQueue.main.async {
                self.isBusy = false
                if let parsed = parsed {
                    self.profile = parsed
                    self.status = "已读取描述文件「\(parsed.name)」"
                } else {
                    self.profile = nil
                    self.profileError = "解析失败：这不像 .mobileprovision。确认没有把它当成 .p12 或压缩包。"
                }
            }
        }
    }

    func loadP12(url: URL, password: String) {
        guard !password.isEmpty else {
            p12Error = "先输入 .p12 的密码（导出证书时设置的）。"
            return
        }
        isBusy = true
        p12Error = nil
        DispatchQueue.global(qos: .userInitiated).async {
            guard let data = FileStore.data(url) else {
                DispatchQueue.main.async {
                    self.isBusy = false
                    self.p12Error = "读不到文件。"
                }
                return
            }
            let result = P12Inspector.inspect(data: data, password: password)
            DispatchQueue.main.async {
                self.isBusy = false
                self.p12 = result
                if !result.isSuccess {
                    self.p12Error = result.statusMessage
                } else {
                    self.status = result.statusMessage
                }
            }
        }
    }

    func loadSample() {
        if let url = SampleLibrary.profile {
            loadProfile(url: url)
        } else {
            profileError = "内置示例描述文件缺失。"
        }
        if let url = SampleLibrary.p12 {
            password = SampleLibrary.sampleP12Password
            loadP12(url: url, password: SampleLibrary.sampleP12Password)
        } else {
            p12Error = "内置示例证书缺失。"
        }
    }

    func clear() {
        profile = nil
        p12 = nil
        profileError = nil
        p12Error = nil
        password = ""
    }

    var matchedCertificates: [X509Summary] {
        guard let profile = profile, let p12 = p12 else { return [] }
        let fingerprints = Set(p12.allCertificates.map { $0.sha256 })
        return profile.certificates.filter { fingerprints.contains($0.sha256) }
    }

    var matchText: String {
        guard let profile = profile else { return "先导入描述文件" }
        guard let p12 = p12, p12.isSuccess else { return "再导入 .p12 才能比对" }
        if matchedCertificates.isEmpty {
            return "不匹配：描述文件里的证书和这份 .p12 不是同一张"
        }
        return "匹配：\(matchedCertificates.count) 张证书指纹一致"
    }

    var isMatched: Bool {
        return !matchedCertificates.isEmpty
    }

    var canCompare: Bool {
        return profile != nil && (p12?.isSuccess ?? false)
    }
}

// MARK: - 主页面

struct CertSingleView: View {
    @StateObject private var model = CertViewModel()
    @State private var udidQuery = ""
    @State private var showRawProfile = false
    @State private var showPasswordField = false

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 14) {
                InkPageHeader(title: "证书与描述文件核验台",
                              subtitle: "导入 .mobileprovision 与 .p12，离线验密、查到期、比对指纹是否配对",
                              seal: "验")
                StepGuideView(steps: [
                    "描述文件：Xcode 开发者后台下载，或从已装的 .ipa 里解出 embedded.mobileprovision。",
                    ".p12：在 Mac 的「钥匙串访问」里选中证书 → 右键导出，设一个密码。",
                    "两个都导入后，看「配对结果」：指纹一致才说明这套证书能重签这个包。"
                ], footNote: "本机 UDID 从 iOS 7 起就不允许 App 读取，需要去「设置 → 通用 → 关于本机」复制，或用爱思助手查看。")

                HStack(spacing: 8) {
                    SampleButton(title: "加载示例证书对", subtitle: "密码已填 inkdev，指纹真实匹配") {
                        model.loadSample()
                    }
                    Spacer(minLength: 0)
                }

                HStack(spacing: 8) {
                    FileImportButton(kind: .profile, label: "导入描述文件") { url in
                        model.loadProfile(url: url)
                    }
                    FileImportButton(kind: .p12, label: "导入 .p12") { url in
                        showPasswordField = true
                        pendingP12URL = url
                    }
                    Spacer(minLength: 0)
                }

                if showPasswordField {
                    passwordCard
                }

                if model.isBusy {
                    HStack(spacing: 8) {
                        ProgressView().tint(InkColor.cinnabar)
                        Text("正在读取证书…").font(InkFont.body(11.5)).foregroundColor(InkColor.inkSoft)
                        Spacer(minLength: 0)
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 10).fill(InkColor.paperRaised))
                }

                if let error = model.profileError {
                    InkNotice(level: .danger, text: error)
                }
                if let error = model.p12Error, !error.isEmpty {
                    InkNotice(level: .danger, text: error)
                }

                if model.profile != nil || model.p12 != nil {
                    matchCard
                }

                if let profile = model.profile {
                    profileCard(profile)
                    udidCard(profile)
                    profileEntitlementsCard(profile)
                    profileCertificatesCard(profile)
                    FoldCard(title: "描述文件 XML 原文", subtitle: "矩阵般的字段都在这里", initiallyExpanded: false) {
                        InkCodeBlock(text: profile.rawXML, maxHeight: 280)
                        HStack {
                            InkTapButton(title: "导出 XML", icon: "square.and.arrow.up") {
                                _ = FileStore.writeExport(name: "描述文件.xml", text: profile.rawXML)
                                model.status = "已导出到「文件 → 我的 iPhone → 墨匠 → 墨匠导出」"
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }

                if let p12 = model.p12, p12.isSuccess {
                    p12Card(p12)
                }

                if model.profile == nil && model.p12 == nil && !model.isBusy {
                    InkCardIntroCert()
                }

                GlossaryLink(detail: "UDID、DeveloperCertificates、get-task-allow、p12 密码…")
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 26)
        }
        .onAppear { consumeExternalImport() }
        .onReceive(InkImportRouter.shared.$pending) { _ in consumeExternalImport() }
    }

    /// 从外部打开的描述文件 / .p12
    private func consumeExternalImport() {
        guard let request = InkImportRouter.shared.pending else { return }
        switch request.kind {
        case .profile:
            InkImportRouter.shared.consume(request)
            model.loadProfile(url: request.url)
        case .p12:
            InkImportRouter.shared.consume(request)
            pendingP12URL = request.url
            showPasswordField = true
        default:
            break
        }
    }

    @State private var pendingP12URL: URL?

    private var passwordCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "lock")
                    .font(.system(size: 11))
                    .foregroundColor(InkColor.cinnabar)
                Text("输入 .p12 密码")
                    .font(InkFont.label(11.5))
                    .foregroundColor(InkColor.ink)
                Spacer(minLength: 0)
                Button("收起") {
                    withAnimation { showPasswordField = false }
                }
                .font(InkFont.label(10.5))
                .foregroundColor(InkColor.inkFaint)
            }
            HStack(spacing: 8) {
                SecureField("导出证书时设置的口令", text: $model.password)
                    .font(InkFont.body(12))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(9)
                    .background(RoundedRectangle(cornerRadius: 8).fill(InkColor.paperDeep.opacity(0.4)))
                Button {
                    if let url = pendingP12URL {
                        model.loadP12(url: url, password: model.password)
                        showPasswordField = false
                    }
                } label: {
                    Text("验密")
                        .font(InkFont.label(12))
                        .foregroundColor(InkColor.paper)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(RoundedRectangle(cornerRadius: 8).fill(InkColor.cinnabar))
                }
                .buttonStyle(.plain)
            }
            Text("密码只用于本机解锁证书包，不会保存，也不会联网。")
                .font(InkFont.body(9.5))
                .foregroundColor(InkColor.inkFaint)
        }
        .inkCard()
    }

    // MARK: 配对结果

    private var matchCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                SealStamp(text: model.isMatched ? "合" : "待", size: 34,
                          color: model.isMatched ? InkColor.jade : InkColor.ochre)
                VStack(alignment: .leading, spacing: 2) {
                    Text("配对结果")
                        .font(InkFont.heading(15))
                        .foregroundColor(InkColor.ink)
                    Text(model.matchText)
                        .font(InkFont.body(11))
                        .foregroundColor(model.canCompare ? (model.isMatched ? InkColor.jade : InkColor.cinnabar) : InkColor.inkFaint)
                }
                Spacer(minLength: 0)
            }
            if model.isMatched, let first = model.matchedCertificates.first {
                Text("共同证书：\(first.shortName)")
                    .font(InkFont.body(11))
                    .foregroundColor(InkColor.inkSoft)
                Text(first.sha256)
                    .font(InkFont.mono(9))
                    .foregroundColor(InkColor.inkFaint)
                    .textSelection(.enabled)
                HStack {
                    TermChipKey(key: "developer-certificates")
                    TermChipKey(key: "sha256")
                    Spacer(minLength: 0)
                }
            }
            if model.canCompare && !model.isMatched {
                Text("常见原因：描述文件属于别的开发者账号，或 .p12 导出的是另一张证书。用同一账号重新导出即可。")
                    .font(InkFont.body(10.5))
                    .foregroundColor(InkColor.inkFaint)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .inkCard()
    }

    // MARK: 描述文件详情

    private func profileCard(_ profile: ProvisioningProfile) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(profile.name)
                        .font(InkFont.heading(16))
                        .foregroundColor(InkColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(profile.teamName + " · " + (profile.teamIdentifiers.first ?? "—"))
                        .font(InkFont.body(11))
                        .foregroundColor(InkColor.inkFaint)
                }
                Spacer(minLength: 0)
                expiryBadge(profile)
            }

            InkDivider()

            KeyValueGrid(rows: [
                ("App ID", profile.appIdentifier.isEmpty ? profile.appIDName : profile.appIdentifier),
                ("类型", profile.provisionsAllDevices ? "企业签（不限设备）" : (profile.devices.isEmpty ? "App Store 发布" : "开发 / Ad Hoc")),
                ("设备数", profile.provisionsAllDevices ? "不限" : "\(profile.devices.count) 台"),
                ("创建时间", profile.creationDate.map { Humanize.shortDate($0) } ?? "—"),
                ("到期时间", profile.expirationDate.map { Humanize.shortDate($0) } ?? "—"),
                ("UUID", profile.uuid),
                ("Xcode 托管", profile.isXcodeManaged ? "是" : "否"),
                ("平台", profile.platforms.isEmpty ? "iOS" : profile.platforms.joined(separator: " / "))
            ])

            if let expiration = profile.expirationDate {
                let total = max(1.0, expiration.timeIntervalSince(profile.creationDate ?? Date()))
                let passed = max(0.0, min(1.0, Date().timeIntervalSince(profile.creationDate ?? Date()) / total))
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(InkColor.lineFaint)
                        Capsule()
                            .fill(profile.isExpired ? InkColor.cinnabar : InkColor.jade.opacity(0.7))
                            .frame(width: proxy.size.width * CGFloat(passed))
                    }
                }
                .frame(height: 5)
            }

            HStack {
                TermChipKey(key: "mobileprovision")
                TermChipKey(key: "certificate-expiry")
                Spacer(minLength: 0)
            }
        }
        .inkCard()
    }

    private func expiryBadge(_ profile: ProvisioningProfile) -> some View {
        let days = profile.daysLeft ?? 0
        let isWarning = days < 30
        return VStack(spacing: 1) {
            Text(profile.isExpired ? "已过期" : "\(max(0, days)) 天")
                .font(InkFont.heading(15))
                .foregroundColor(profile.isExpired ? InkColor.cinnabar : (isWarning ? InkColor.ochre : InkColor.jade))
            Text(profile.isExpired ? "需重新签名" : "剩余")
                .font(InkFont.body(9))
                .foregroundColor(InkColor.inkFaint)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill((profile.isExpired ? InkColor.cinnabar : (isWarning ? InkColor.ochre : InkColor.jade)).opacity(0.08))
        )
    }

    // MARK: UDID

    private func udidCard(_ profile: ProvisioningProfile) -> some View {
        FoldCard(title: "设备名单", subtitle: profile.provisionsAllDevices ? "企业签不限设备" : "\(profile.devices.count) 台 UDID", initiallyExpanded: false) {
            if profile.provisionsAllDevices {
                InkNotice(level: .info, text: "这是企业描述文件，不限制设备数量，任何 iPhone 都能装（但容易掉签）。")
            } else if profile.devices.isEmpty {
                Text("没有设备列表：这是 App Store 发布描述文件，不需要登记 UDID。")
                    .font(InkFont.body(11))
                    .foregroundColor(InkColor.inkFaint)
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 10))
                        .foregroundColor(InkColor.inkFaint)
                    TextField("粘贴你的 UDID 查是否在名单里", text: $udidQuery)
                        .font(InkFont.mono(10.5))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 8).fill(InkColor.paperDeep.opacity(0.4)))

                if !udidQuery.isEmpty {
                    let normalized = udidQuery.replacingOccurrences(of: "-", with: "").uppercased()
                    let found = profile.devices.contains {
                        $0.replacingOccurrences(of: "-", with: "").uppercased() == normalized
                    }
                    InkNotice(level: found ? .success : .warning,
                              text: found ? "在名单里：这台设备可以安装。" : "不在名单里：装上也会被系统拒绝，需要把 UDID 加进描述文件后重新下载。")
                }

                ForEach(profile.devices.indices, id: \.self) { index in
                    Text(profile.devices[index])
                        .font(InkFont.mono(9.5))
                        .foregroundColor(InkColor.inkSoft)
                        .textSelection(.enabled)
                        .padding(.vertical, 1)
                }
                HStack {
                    TermChipKey(key: "udid")
                    Spacer(minLength: 0)
                }
            }
        }
    }

    // MARK: 权限

    private func profileEntitlementsCard(_ profile: ProvisioningProfile) -> some View {
        FoldCard(title: "开放权限", subtitle: "\(profile.entitlements.count) 项", initiallyExpanded: false) {
            let keys = profile.entitlements.keys.sorted()
            ForEach(keys, id: \.self) { key in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Text(key)
                            .font(InkFont.mono(10))
                            .foregroundColor(InkColor.ink)
                            .textSelection(.enabled)
                        TermChipKey(key: key)
                        Spacer(minLength: 0)
                    }
                    Text(entitlementValue(profile.entitlements[key]))
                        .font(InkFont.body(10.5))
                        .foregroundColor(InkColor.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 3)
                InkDivider()
            }
        }
    }

    private func entitlementValue(_ value: Any?) -> String {
        guard let value = value else { return "—" }
        if let bool = value as? Bool { return bool ? "true（已授予）" : "false（未授予）" }
        if let string = value as? String { return string }
        if let array = value as? [Any] {
            return array.map { $0 as? String ?? String(describing: $0) }.joined(separator: "\n")
        }
        return String(describing: value)
    }

    // MARK: 证书

    private func profileCertificatesCard(_ profile: ProvisioningProfile) -> some View {
        FoldCard(title: "内嵌证书", subtitle: "\(profile.certificates.count) 张", initiallyExpanded: false) {
            ForEach(profile.certificates.indices, id: \.self) { index in
                certificateBlock(profile.certificates[index])
            }
        }
    }

    private func certificateBlock(_ cert: X509Summary) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(cert.shortName)
                    .font(InkFont.label(11.5))
                    .foregroundColor(InkColor.ink)
                    .lineLimit(2)
                Spacer(minLength: 0)
                StatusPill(text: cert.isExpired ? "已过期" : "有效",
                           ok: !cert.isExpired)
            }
            Text("有效期至 " + (cert.notAfter.map { Humanize.shortDate($0) } ?? "—"))
                .font(InkFont.body(10))
                .foregroundColor(InkColor.inkFaint)
            Text("SHA-256 " + cert.sha256)
                .font(InkFont.mono(8.5))
                .foregroundColor(InkColor.inkFaint)
                .textSelection(.enabled)
            Text("SHA-1 " + cert.sha1)
                .font(InkFont.mono(8.5))
                .foregroundColor(InkColor.inkFaint)
                .textSelection(.enabled)
        }
        .padding(.vertical, 5)
    }

    // MARK: p12

    private func p12Card(_ p12: P12Inspection) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                SealStamp(text: "钥", size: 32, color: InkColor.gold)
                VStack(alignment: .leading, spacing: 2) {
                    Text("证书包 .p12")
                        .font(InkFont.heading(15))
                        .foregroundColor(InkColor.ink)
                    Text(p12.statusMessage)
                        .font(InkFont.body(10.5))
                        .foregroundColor(InkColor.jade)
                }
                Spacer(minLength: 0)
            }
            KeyValueGrid(rows: [
                ("身份证书", p12.identity?.shortName ?? "没有读到"),
                ("证书链", "\(p12.chain.count) 张"),
                ("到期时间", p12.identity?.notAfter.map { Humanize.shortDate($0) } ?? "—"),
                ("剩余", p12.identity?.daysLeft.map { "\($0) 天" } ?? "—")
            ])
            if let identity = p12.identity {
                VStack(alignment: .leading, spacing: 2) {
                    Text("SHA-256 " + identity.sha256)
                        .font(InkFont.mono(8.5))
                        .foregroundColor(InkColor.inkFaint)
                        .textSelection(.enabled)
                    Text("SHA-1 " + identity.sha1)
                        .font(InkFont.mono(8.5))
                        .foregroundColor(InkColor.inkFaint)
                        .textSelection(.enabled)
                }
            }
            HStack {
                TermChipKey(key: "p12")
                TermChipKey(key: "codesign")
                Spacer(minLength: 0)
            }
        }
        .inkCard()
    }
}

// MARK: - 介绍卡

struct InkCardIntroCert: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            InkSectionTitle(title: "自签前先排雷", hint: "三件事必须同时成立")
            certCheckRow("1", "描述文件没过期", "到期后 App 一打开就闪退，重签即可。")
            certCheckRow("2", "你的设备在名单里", "开发 / Ad Hoc 描述文件只认登记过的 UDID。")
            certCheckRow("3", "证书指纹配对", "用别人的描述文件配自己的证书，是最常见的自签失败。")
            InkNotice(level: .info, text: "本工具只读文件、不联网，也不会保存你的密码。")
        }
        .inkCard()
    }

    private func certCheckRow(_ number: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Text(number)
                .font(InkFont.label(11))
                .foregroundColor(InkColor.paper)
                .frame(width: 18, height: 18)
                .background(Circle().fill(InkColor.cinnabar.opacity(0.85)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(InkFont.label(12)).foregroundColor(InkColor.ink)
                Text(detail).font(InkFont.body(10.5)).foregroundColor(InkColor.inkFaint)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }
}
