import SwiftUI

/// 模块页脚的术语入口
struct GlossaryLink: View {
    var title: String = "术语白话卡 · 边用边学"
    var detail: String = "所有专业名词都有人话解释，点开随时查"
    @State private var show = false

    var body: some View {
        Button {
            show = true
        } label: {
            HStack(spacing: 10) {
                SealStamp(text: "典", size: 30, color: InkColor.gold)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(InkFont.label(12))
                        .foregroundColor(InkColor.ink)
                    Text(detail)
                        .font(InkFont.body(10))
                        .foregroundColor(InkColor.inkFaint)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(InkColor.inkFaint)
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(InkColor.paperRaised.opacity(0.85))
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .stroke(InkColor.lineFaint, lineWidth: 0.8))
            )
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $show) {
            GlossaryView()
        }
    }
}

/// 顶部 3 个关键读数
struct FactStrip: View {
    var items: [(String, String)]

    var body: some View {
        HStack(spacing: 8) {
            ForEach(items.indices, id: \.self) { index in
                let item = items[index]
                VStack(spacing: 3) {
                    Text(item.1)
                        .font(InkFont.heading(14))
                        .foregroundColor(InkColor.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(item.0)
                        .font(InkFont.body(9.5))
                        .foregroundColor(InkColor.inkFaint)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(InkColor.paperDeep.opacity(0.45))
                )
            }
        }
    }
}

/// 可折叠的小节
struct FoldCard<Content: View>: View {
    var title: String
    var subtitle: String? = nil
    var initiallyExpanded: Bool = true
    @ViewBuilder var content: () -> Content
    @State private var expanded: Bool

    init(title: String,
         subtitle: String? = nil,
         initiallyExpanded: Bool = true,
         @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.initiallyExpanded = initiallyExpanded
        self.content = content
        _expanded = State(initialValue: initiallyExpanded)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { expanded.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Rectangle()
                        .fill(InkColor.cinnabar)
                        .frame(width: 3, height: 14)
                        .clipShape(RoundedRectangle(cornerRadius: 1.5))
                    Text(title)
                        .font(InkFont.heading(14.5))
                        .foregroundColor(InkColor.ink)
                    if let subtitle = subtitle {
                        Text(subtitle)
                            .font(InkFont.body(10))
                            .foregroundColor(InkColor.inkFaint)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundColor(InkColor.inkFaint)
                }
            }
            .buttonStyle(.plain)
            if expanded {
                content()
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(InkColor.paperRaised)
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .stroke(InkColor.lineFaint, lineWidth: 0.8))
        )
    }
}
