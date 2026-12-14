import SwiftUI

// MARK: - 入口

@main
struct InkDevApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                .preferredColorScheme(.light)
        }
    }
}

// MARK: - 模块

enum InkModule: String, CaseIterable, Identifiable {
    case ipa = "透视"
    case cert = "验签"
    case crash = "诊断"
    case format = "工坊"
    case probe = "探针"
    case deb = "安检"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .ipa: return "IPA 透视"
        case .cert: return "证书核验"
        case .crash: return "崩溃诊断"
        case .format: return "格式工坊"
        case .probe: return "设备探针"
        case .deb: return "插件安检"
        }
    }

    var icon: String {
        switch self {
        case .ipa: return "shippingbox"
        case .cert: return "checkmark.seal"
        case .crash: return "stethoscope"
        case .format: return "square.grid.2x2"
        case .probe: return "gauge"
        case .deb: return "shield.lefthalf.filled"
        }
    }
}

// MARK: - 根视图

struct RootView: View {
    @State private var selected: InkModule = .ipa
    @State private var crashSegment = 0
    @State private var showGlossary = false
    @State private var showAbout = false
    @StateObject private var router = InkImportRouter.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            PaperBackground()

            VStack(spacing: 0) {
                topBar
                    .padding(.horizontal, 18)
                    .padding(.top, 6)
                    .padding(.bottom, 8)

                ZStack {
                    IPAModuleView()
                        .opacity(selected == .ipa ? 1.0 : 0)
                        .allowsHitTesting(selected == .ipa)
                    CertModuleView()
                        .opacity(selected == .cert ? 1.0 : 0)
                        .allowsHitTesting(selected == .cert)
                    CrashModuleView(segment: $crashSegment)
                        .opacity(selected == .crash ? 1.0 : 0)
                        .allowsHitTesting(selected == .crash)
                    FormatModuleView()
                        .opacity(selected == .format ? 1.0 : 0)
                        .allowsHitTesting(selected == .format)
                    ProbeModuleView()
                        .opacity(selected == .probe ? 1.0 : 0)
                        .allowsHitTesting(selected == .probe)
                    DebModuleView()
                        .opacity(selected == .deb ? 1.0 : 0)
                        .allowsHitTesting(selected == .deb)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                bottomBar
            }
        }
        .sheet(isPresented: $showGlossary) {
            GlossaryView()
        }
        .sheet(isPresented: $showAbout) {
            AboutView()
        }
        .onOpenURL { url in
            router.accept(url: url)
        }
        .onReceive(AIInbox.shared.$pending) { payload in
            guard payload != nil else { return }
            withAnimation(.easeInOut(duration: 0.18)) {
                crashSegment = 1
                selected = .crash
            }
        }
        .onReceive(router.$pending) { request in
            guard let request = request else { return }
            withAnimation(.easeInOut(duration: 0.16)) {
                selected = request.module
            }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                router.importInboxIfNeeded()
            }
        }
        .alert("打不开这个文件", isPresented: Binding(
            get: { router.message != nil },
            set: { if !$0 { router.message = nil } }
        )) {
            Button("知道了", role: .cancel) { router.message = nil }
        } message: {
            Text(router.message ?? "")
        }
    }

    // MARK: 顶栏

    private var topBar: some View {
        HStack(alignment: .center, spacing: 10) {
            SealStamp(text: "墨匠", size: 40)
            VStack(alignment: .leading, spacing: 1) {
                Text("墨匠")
                    .font(InkFont.title(22))
                    .foregroundColor(InkColor.ink)
                Text("开发者离线百宝箱 · 零联网 · 纯原生")
                    .font(InkFont.body(9.8))
                    .foregroundColor(InkColor.inkFaint)
            }
            Spacer(minLength: 0)
            Button {
                showGlossary = true
            } label: {
                Image(systemName: "character.book.closed")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(InkColor.inkSoft)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(InkColor.paperRaised))
                    .overlay(Circle().stroke(InkColor.lineFaint, lineWidth: 0.8))
            }
            .buttonStyle(.plain)
            Button {
                showAbout = true
            } label: {
                Image(systemName: "info")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(InkColor.inkSoft)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(InkColor.paperRaised))
                    .overlay(Circle().stroke(InkColor.lineFaint, lineWidth: 0.8))
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: 底栏

    private var bottomBar: some View {
        HStack(spacing: 2) {
            ForEach(InkModule.allCases) { module in
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) { selected = module }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: module.icon)
                            .font(.system(size: 15, weight: selected == module ? .semibold : .regular))
                            .frame(height: 18)
                        Text(module.rawValue)
                            .font(InkFont.label(9.5))
                    }
                    .foregroundColor(selected == module ? InkColor.cinnabar : InkColor.inkFaint)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(
                        VStack {
                            Spacer()
                            if selected == module {
                                Capsule()
                                    .fill(InkColor.cinnabar)
                                    .frame(width: 18, height: 2.5)
                            }
                        }
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 2)
        .background(
            InkColor.paper.opacity(0.96)
                .overlay(Rectangle().fill(InkColor.line.opacity(0.5)).frame(height: 0.7), alignment: .top)
        )
    }
}

// MARK: - 关于

struct AboutView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .center, spacing: 12) {
                        SealStamp(text: "墨匠", size: 56)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("墨匠 InkDev")
                                .font(InkFont.title(22))
                                .foregroundColor(InkColor.ink)
                            Text("版本 2.1.0 · iOS 16+")
                                .font(InkFont.body(11))
                                .foregroundColor(InkColor.inkFaint)
                        }
                        Spacer(minLength: 0)
                    }

                    InkNotice(level: .success, text: "默认离线：.ipa、.deb、证书、崩溃日志、SQLite、dSYM 都只在本机解析，绝不上传。只有 AI 对话、网络诊断、API 调试在你主动点按时联网。")

                    VStack(alignment: .leading, spacing: 8) {
                        InkSectionTitle(title: "六大模块 · 12 项专业能力")
                        aboutRow("shippingbox", "透视", "单包、深度安全扫描、Mach-O 高级分析、双包对比。")
                        aboutRow("checkmark.seal", "验签", "单份验签、多份签名与描述文件并排对比、UDID 授权。")
                        aboutRow("stethoscope", "诊断", "批量崩溃、dSYM 符号化、中文报告、AI 技术诊断。")
                        aboutRow("square.grid.2x2", "工坊", "配置编辑、SQLite 浏览器、IPA·DEB 文件管理。")
                        aboutRow("gauge", "探针", "系统监控与压测、网络与 DNS、API 调试实验室。")
                        aboutRow("shield.lefthalf.filled", "安检", "六维 DEB 行为矩阵、DYLIB 注入与敏感行为检测、报告中心（HTML / JSON / PDF）。")
                    }
                    .inkCard()

                    VStack(alignment: .leading, spacing: 8) {
                        InkSectionTitle(title: "联网边界")
                        Text("这类工具最怕把用户的证书、App 包、崩溃日志传出去。所以离线解析层里没有任何网络代码：没有服务器，没有账号，没有统计。只有 AI 对话、网络诊断、API 调试三个工具会在你主动点按时发请求，Key 只存在本机钥匙串。")
                            .font(InkFont.body(11.5))
                            .foregroundColor(InkColor.inkSoft)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .inkCard()

                    Text("术语解释数量：\(TermLibrary.all.count) 条 · 全部简体中文")
                        .font(InkFont.body(10))
                        .foregroundColor(InkColor.inkFaint)
                }
                .padding(18)
            }
            .background(PaperBackground())
            .navigationTitle("关于墨匠")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("关闭") { dismiss() }
                        .foregroundColor(InkColor.cinnabar)
                }
            }
        }
    }

    private func aboutRow(_ icon: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: icon)
                .font(.system(size: 12))
                .foregroundColor(InkColor.cinnabar)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(InkFont.label(12)).foregroundColor(InkColor.ink)
                Text(detail)
                    .font(InkFont.body(10.5))
                    .foregroundColor(InkColor.inkFaint)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }
}
