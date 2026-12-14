import SwiftUI
import UniformTypeIdentifiers

// MARK: - 3 步操作指引

struct StepItem: Identifiable {
    let id = UUID()
    var text: String
    var symbol: String

    init(_ text: String, _ symbol: String = "1.circle") {
        self.text = text
        self.symbol = symbol
    }
}

struct StepGuideView: View {
    var title: String = "3 步上手"
    var steps: [String]
    var footNote: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                Image(systemName: "list.number")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(InkColor.cinnabar)
                Text(title)
                    .font(InkFont.label(11.5))
                    .foregroundColor(InkColor.cinnabar)
                Spacer(minLength: 0)
            }
            ForEach(steps.indices, id: \.self) { index in
                let step = steps[index]
                HStack(alignment: .top, spacing: 9) {
                    ZStack {
                        Circle()
                            .fill(InkColor.cinnabar.opacity(0.10))
                            .frame(width: 19, height: 19)
                        Text("\(index + 1)")
                            .font(InkFont.label(10.5))
                            .foregroundColor(InkColor.cinnabar)
                    }
                    Text(step)
                        .font(InkFont.body(11.8))
                        .foregroundColor(InkColor.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if let footNote = footNote, !footNote.isEmpty {
                Text(footNote)
                    .font(InkFont.body(10.3))
                    .foregroundColor(InkColor.inkFaint)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 1)
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(InkColor.cinnabar.opacity(0.045))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(InkColor.cinnabar.opacity(0.22), lineWidth: 0.8)
                )
        )
    }
}

// MARK: - 示例样本按钮

struct SampleButton: View {
    var title: String = "加载示例样本"
    var subtitle: String? = nil
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: "sparkles")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(InkColor.gold)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(InkFont.label(12))
                        .foregroundColor(InkColor.ink)
                    if let subtitle = subtitle {
                        Text(subtitle)
                            .font(InkFont.body(10))
                            .foregroundColor(InkColor.inkFaint)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(InkColor.gold)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(InkColor.gold.opacity(0.08))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(InkColor.gold.opacity(0.35), lineWidth: 0.8)
                    )
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 术语卡

struct TermSheetView: View {
    let term: Term
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 10) {
                        SealStamp(text: String(term.category.prefix(1)), size: 34)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(term.title)
                                .font(InkFont.heading(17))
                                .foregroundColor(InkColor.ink)
                            Text(term.category)
                                .font(InkFont.body(10.5))
                                .foregroundColor(InkColor.inkFaint)
                        }
                        Spacer(minLength: 0)
                    }
                    termBlock("这是什么", term.plain, "book")
                    termBlock("有什么用", term.usage, "wand.and.stars")
                    termBlock("自签 / 开发注意", term.note, "exclamationmark.triangle")
                }
                .padding(18)
            }
            .background(PaperBackground())
            .navigationTitle("术语白话卡")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("知道了") { dismiss() }
                        .foregroundColor(InkColor.cinnabar)
                }
            }
        }
    }

    private func termBlock(_ title: String, _ text: String, _ symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(InkColor.cinnabar)
                Text(title)
                    .font(InkFont.label(11.5))
                    .foregroundColor(InkColor.cinnabar)
            }
            Text(text)
                .font(InkFont.body(13))
                .foregroundColor(InkColor.inkSoft)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(InkColor.paperRaised)
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(InkColor.lineFaint, lineWidth: 0.8))
        )
    }
}

/// 小药丸：点开术语解释
struct TermChip: View {
    let term: Term
    @State private var show = false

    var body: some View {
        Button {
            show = true
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "questionmark.circle")
                    .font(.system(size: 9.5, weight: .semibold))
                Text(term.title.split(separator: "（").first.map(String.init) ?? term.title)
                    .font(InkFont.label(10))
                    .lineLimit(1)
            }
            .foregroundColor(InkColor.cinnabar)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(
                Capsule()
                    .fill(InkColor.cinnabar.opacity(0.07))
                    .overlay(Capsule().stroke(InkColor.cinnabar.opacity(0.28), lineWidth: 0.7))
            )
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $show) {
            TermSheetView(term: term)
        }
    }
}

/// 按 key 查找的术语小卡；查不到就返回 nil，方便调用处写 `TermChip(key:)`
struct TermChipKey: View {
    let key: String
    var fallbackTitle: String? = nil

    var body: some View {
        if let term = TermLibrary.term(for: key) {
            TermChip(term: term)
        } else if let fallbackTitle = fallbackTitle {
            Text(fallbackTitle)
                .font(InkFont.label(9.5))
                .foregroundColor(InkColor.inkFaint)
                .padding(.horizontal, 6)
                .padding(.vertical, 2.5)
                .background(Capsule().fill(InkColor.lineFaint.opacity(0.5)))
        }
    }
}

/// 行内展开的释义，适合放在字段后面
struct TermInline: View {
    let term: Term
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) { expanded.toggle() }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "lightbulb")
                        .font(.system(size: 9.5, weight: .semibold))
                    Text(expanded ? "收起白话解释" : "这是什么？")
                        .font(InkFont.label(10))
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                }
                .foregroundColor(InkColor.gold)
            }
            .buttonStyle(.plain)
            if expanded {
                Text(term.plain + " " + term.usage + " " + term.note)
                    .font(InkFont.body(10.8))
                    .foregroundColor(InkColor.inkSoft)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(InkColor.gold.opacity(0.06))
                    )
            }
        }
    }
}

// MARK: - 术语总表

struct GlossaryView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        NavigationStack {
            ZStack {
                PaperBackground()
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        Text("把生硬的名词翻成人话：它是什么、干什么用、自签时要注意什么。")
                            .font(InkFont.body(11.5))
                            .foregroundColor(InkColor.inkFaint)
                            .padding(.bottom, 2)
                        ForEach(TermLibrary.search(query)) { term in
                            NavigationLink {
                                TermSheetView(term: term)
                            } label: {
                                HStack(spacing: 10) {
                                    SealStamp(text: String(term.category.prefix(1)), size: 26)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(term.title)
                                            .font(InkFont.label(12.5))
                                            .foregroundColor(InkColor.ink)
                                        Text(term.plain)
                                            .font(InkFont.body(10.3))
                                            .foregroundColor(InkColor.inkFaint)
                                            .lineLimit(2)
                                    }
                                    Spacer(minLength: 0)
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 9, weight: .semibold))
                                        .foregroundColor(InkColor.inkFaint)
                                }
                                .padding(10)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(InkColor.paperRaised)
                                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .stroke(InkColor.lineFaint, lineWidth: 0.7))
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle("术语白话卡")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "搜索术语，例如 cryptid、Jetsam")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("关闭") { dismiss() }
                        .foregroundColor(InkColor.cinnabar)
                }
            }
        }
    }
}

// MARK: - 文件导入

enum FileKind: Hashable {
    case ipa
    case profile
    case p12
    case crash
    case font
    case plist
    case deb
    case dylib
    case dsym
    case sqlite
    case config
    case any

    var title: String {
        switch self {
        case .ipa: return "选择 .ipa 文件"
        case .profile: return "选择 .mobileprovision"
        case .p12: return "选择 .p12 证书"
        case .crash: return "选择 .ips / .crash"
        case .font: return "选择 .ttf / .otf"
        case .plist: return "选择 .plist"
        case .deb: return "选择 .deb 文件"
        case .dylib: return "选择 .dylib 文件"
        case .dsym: return "选择 .dSYM.zip"
        case .sqlite: return "选择 .sqlite / .db"
        case .config: return "选择配置文件"
        case .any: return "选择文件"
        }
    }

    /// 选择器一律放开到 `.item`。系统没登记 UTI 的 .ipa / .deb / .ips / .mobileprovision
    /// 如果在内容类型上收紧，会在「文件」App 里变灰点不了，所以这里不做类型过滤，
    /// 选完再按后缀核对，避免误选。
    var pickerTypes: [UTType] { [.item] }

    /// 用来核对选中的后缀；.any 不核对
    var expectedExtensions: [String] {
        switch self {
        case .ipa: return ["ipa", "zip"]
        case .profile: return ["mobileprovision", "provisionprofile"]
        case .p12: return ["p12", "pfx"]
        case .crash: return ["ips", "crash", "panic", "txt", "log"]
        case .font: return ["ttf", "otf", "ttc", "otc"]
        case .plist: return ["plist", "mobileconfig"]
        case .deb: return ["deb", "udeb"]
        case .dylib: return ["dylib", "so", "framework"]
        case .dsym: return ["dsym", "dwarf", "zip"]
        case .sqlite: return ["sqlite", "sqlite3", "db", "db3"]
        case .config: return ["plist", "json", "xml", "entitlements", "mobileconfig", "conf"]
        case .any: return []
        }
    }

    var expectedHint: String {
        switch self {
        case .ipa: return ".ipa 安装包"
        case .profile: return ".mobileprovision 描述文件"
        case .p12: return ".p12 证书"
        case .crash: return ".ips / .crash 崩溃日志"
        case .font: return ".ttf / .otf 字体"
        case .plist: return ".plist 文件"
        case .deb: return ".deb 安装包"
        case .dylib: return ".dylib 动态库"
        case .dsym: return ".dSYM.zip 或 DWARF 文件"
        case .sqlite: return ".sqlite / .db 数据库"
        case .config: return ".plist / .json / .entitlements 配置"
        case .any: return "任意文件"
        }
    }

    /// 这个类型的文件交给哪个模块处理
    var module: InkModule {
        switch self {
        case .ipa: return .ipa
        case .deb, .dylib: return .deb
        case .profile, .p12: return .cert
        case .crash, .dsym: return .crash
        case .font, .plist, .sqlite, .config: return .format
        case .any: return .ipa
        }
    }

    /// 按后缀判断文件类型；认不出来返回 nil
    static func kind(forExtension ext: String) -> FileKind? {
        let lower = ext.lowercased()
        guard !lower.isEmpty else { return nil }
        let ordered: [FileKind] = [.dylib, .deb, .profile, .p12, .dsym, .sqlite, .crash, .font, .plist, .config, .ipa]
        return ordered.first { $0.expectedExtensions.contains(lower) }
    }
}

struct FileImportButton: View {
    var kind: FileKind
    var label: String? = nil
    var systemImage: String = "square.and.arrow.down"
    var accent: Color = InkColor.cinnabar
    var onPick: (URL) -> Void

    @State private var isPresented = false
    @State private var errorMessage: String?
    @State private var mismatchedURL: URL?

    var body: some View {
        Button {
            isPresented = true
        } label: {
            HStack(spacing: 7) {
                Image(systemName: systemImage)
                    .font(.system(size: 12, weight: .semibold))
                Text(label ?? kind.title)
                    .font(InkFont.label(12))
            }
            .foregroundColor(accent)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(accent.opacity(0.09))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(accent.opacity(0.35), lineWidth: 0.8))
            )
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $isPresented) {
            InkDocumentPicker(contentTypes: kind.pickerTypes) { url in
                isPresented = false
                receive(url)
            } onCancel: {
                isPresented = false
            }
        }
        .alert("这个文件打不开", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("知道了", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
        .confirmationDialog("文件类型对不上", isPresented: Binding(
            get: { mismatchedURL != nil },
            set: { if !$0 { mismatchedURL = nil } }
        ), titleVisibility: .visible) {
            Button("仍然尝试") {
                if let url = mismatchedURL {
                    mismatchedURL = nil
                    deliver(url)
                }
            }
            Button("重新选择") {
                mismatchedURL = nil
                reopenPicker()
            }
            Button("取消", role: .cancel) { mismatchedURL = nil }
        } message: {
            Text("这里期待的是\(kind.expectedHint)，选中的像是别的类型。仍然可以试着解析，但可能读不出来。")
        }
    }

    private func receive(_ url: URL) {
        let ext = url.pathExtension.lowercased()
        if kind != .any, !ext.isEmpty, !kind.expectedExtensions.contains(ext) {
            mismatchedURL = url
            return
        }
        deliver(url)
    }

    private func deliver(_ url: URL) {
        switch FileStore.stageFile(at: url) {
        case .success(let staged):
            onPick(staged)
        case .failure(let failure):
            errorMessage = failure.message
        }
    }

    private func reopenPicker() {
        // 等提示收完再弹选择器，否则系统会丢掉这次呈现
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            isPresented = true
        }
    }
}

// MARK: - 提示条

struct InkNotice: View {
    enum Level {
        case info, success, warning, danger
    }
    var level: Level = .info
    var text: String

    private var color: Color {
        switch level {
        case .info: return InkColor.inkSoft
        case .success: return InkColor.jade
        case .warning: return InkColor.ochre
        case .danger: return InkColor.cinnabar
        }
    }

    private var icon: String {
        switch level {
        case .info: return "info.circle"
        case .success: return "checkmark.seal"
        case .warning: return "exclamationmark.triangle"
        case .danger: return "xmark.octagon"
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundColor(color)
            Text(text)
                .font(InkFont.body(11.5))
                .foregroundColor(color.opacity(0.92))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(color.opacity(0.06))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(color.opacity(0.25), lineWidth: 0.7))
        )
    }
}

// MARK: - 小按钮

struct InkTapButton: View {
    var title: String
    var icon: String? = nil
    var filled: Bool = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon = icon {
                    Image(systemName: icon)
                        .font(.system(size: 10.5, weight: .semibold))
                }
                Text(title)
                    .font(InkFont.label(11.5))
            }
            .foregroundColor(filled ? InkColor.paper : InkColor.cinnabar)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(filled ? InkColor.cinnabar : InkColor.cinnabar.opacity(0.07))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(InkColor.cinnabar.opacity(filled ? 0 : 0.35), lineWidth: 0.8))
            )
        }
        .buttonStyle(.plain)
    }
}
