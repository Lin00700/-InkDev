import SwiftUI

/// 模块内的顶部分段切换：横向可滚动，选中项用朱砂底
struct InkSegmentBar: View {
    let titles: [String]
    @Binding var index: Int
    var compact: Bool = false

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(titles.indices, id: \.self) { item in
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            index = item
                        }
                    } label: {
                        Text(titles[item])
                            .font(InkFont.label(compact ? 11 : 12))
                            .foregroundColor(index == item ? InkColor.paper : InkColor.inkSoft)
                            .padding(.horizontal, compact ? 10 : 12)
                            .padding(.vertical, compact ? 6 : 7)
                            .background(
                                Capsule()
                                    .fill(index == item ? InkColor.cinnabar : InkColor.paperRaised)
                                    .overlay(
                                        Capsule().stroke(index == item ? Color.clear : InkColor.line,
                                                         lineWidth: 0.8)
                                    )
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 1)
        }
    }
}

/// 页面内的「专业功能」标记
struct ExpertBadge: View {
    var text: String = "专业"

    var body: some View {
        Text(text)
            .font(InkFont.label(8.5))
            .foregroundColor(InkColor.gold)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(Capsule().fill(InkColor.gold.opacity(0.10)))
            .overlay(Capsule().stroke(InkColor.gold.opacity(0.35), lineWidth: 0.6))
    }
}

/// 小标题 + 说明的两行卡片头，给各专业功能复用
struct FeatureHeader: View {
    var seal: String
    var title: String
    var subtitle: String
    var badge: String? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            SealStamp(text: seal, size: 34)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(InkFont.heading(17))
                        .foregroundColor(InkColor.ink)
                    if let badge = badge {
                        ExpertBadge(text: badge)
                    }
                }
                Text(subtitle)
                    .font(InkFont.body(10.8))
                    .foregroundColor(InkColor.inkFaint)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }
}

/// 带进度/忙碌状态的条
struct BusyStrip: View {
    var text: String

    var body: some View {
        HStack(spacing: 8) {
            ProgressView().tint(InkColor.cinnabar)
            Text(text)
                .font(InkFont.body(11.5))
                .foregroundColor(InkColor.inkSoft)
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(InkColor.paperRaised))
    }
}

/// 空态引导：图标 + 标题 + 两行说明 + 一个动作按钮
struct EmptyGuide: View {
    var icon: String
    var title: String
    var message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 9) {
            Image(systemName: icon)
                .font(.system(size: 28, weight: .light))
                .foregroundColor(InkColor.inkFaint.opacity(0.7))
            Text(title)
                .font(InkFont.heading(14))
                .foregroundColor(InkColor.inkSoft)
            Text(message)
                .font(InkFont.body(11))
                .foregroundColor(InkColor.inkFaint)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let actionTitle = actionTitle, let action = action {
                InkTapButton(title: actionTitle, icon: "plus", filled: true, action: action)
                    .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
        .padding(.horizontal, 14)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(InkColor.paperRaised)
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .stroke(InkColor.lineFaint, lineWidth: 0.8))
        )
    }
}

/// 风险等级徽章（安全扫描 / 行为矩阵共用）
struct RiskPill: View {
    var text: String
    var color: Color

    var body: some View {
        Text(text)
            .font(InkFont.label(9.5))
            .foregroundColor(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(color.opacity(0.10)))
            .overlay(Capsule().stroke(color.opacity(0.35), lineWidth: 0.6))
    }
}

/// 多选导入按钮：一次选多份文件，逐个复制进沙盒后回调
struct MultiFileImportButton: View {
    var label: String
    var systemImage: String = "square.and.arrow.down.on.square"
    var accent: Color = InkColor.cinnabar
    var onPick: ([URL]) -> Void

    @State private var isPresented = false
    @State private var errorMessage: String?

    var body: some View {
        Button {
            isPresented = true
        } label: {
            HStack(spacing: 6) {
                Image(systemName: systemImage)
                    .font(.system(size: 12, weight: .semibold))
                Text(label)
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
            InkMultiDocumentPicker(contentTypes: [.item]) { urls in
                isPresented = false
                var staged: [URL] = []
                var failures: [String] = []
                for url in urls {
                    switch FileStore.stageFile(at: url) {
                    case .success(let copy): staged.append(copy)
                    case .failure(let failure): failures.append(failure.message)
                    }
                }
                if !staged.isEmpty { onPick(staged) }
                if let first = failures.first { errorMessage = first }
            } onCancel: {
                isPresented = false
            }
        }
        .alert("有一部分文件没能导入", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("知道了", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }
}


/// 名称 + 计数的小结构，避免在 ForEach 里用元组 key path
struct CountItem: Identifiable {
    let id = UUID()
    let name: String
    let count: Int
}
