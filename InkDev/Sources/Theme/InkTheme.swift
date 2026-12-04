import SwiftUI

// MARK: - 墨匠配色

enum InkColor {
    /// 宣纸米白
    static let paper = Color(red: 0.965, green: 0.945, blue: 0.890)
    /// 略深的纸色，用于卡片
    static let paperRaised = Color(red: 0.985, green: 0.970, blue: 0.930)
    /// 纸的阴影面
    static let paperDeep = Color(red: 0.925, green: 0.895, blue: 0.815)
    /// 墨黑
    static let ink = Color(red: 0.105, green: 0.100, blue: 0.090)
    /// 淡墨
    static let inkSoft = Color(red: 0.290, green: 0.275, blue: 0.245)
    /// 更淡的墨，附注文字
    static let inkFaint = Color(red: 0.500, green: 0.480, blue: 0.430)
    /// 朱砂
    static let cinnabar = Color(red: 0.690, green: 0.227, blue: 0.180)
    /// 朱砂浅色
    static let cinnabarSoft = Color(red: 0.850, green: 0.470, blue: 0.400)
    /// 藤黄 / 旧金
    static let gold = Color(red: 0.660, green: 0.535, blue: 0.310)
    /// 分隔线
    static let line = Color(red: 0.820, green: 0.780, blue: 0.690)
    /// 极淡的线
    static let lineFaint = Color(red: 0.880, green: 0.850, blue: 0.780)
    /// 黛青，用于「正常 / 通过」
    static let jade = Color(red: 0.180, green: 0.380, blue: 0.320)
    /// 赭石，用于警告
    static let ochre = Color(red: 0.620, green: 0.400, blue: 0.130)
}

// MARK: - 字体

enum InkFont {
    static func title(_ size: CGFloat) -> Font {
        .system(size: size, weight: .semibold, design: .serif)
    }
    static func heading(_ size: CGFloat) -> Font {
        .system(size: size, weight: .medium, design: .serif)
    }
    static func body(_ size: CGFloat) -> Font {
        .system(size: size, weight: .regular, design: .default)
    }
    static func label(_ size: CGFloat) -> Font {
        .system(size: size, weight: .medium, design: .default)
    }
    static func mono(_ size: CGFloat) -> Font {
        .system(size: size, weight: .regular, design: .monospaced)
    }
}

// MARK: - 宣纸背景

struct PaperBackground: View {
    var body: some View {
        ZStack {
            InkColor.paper
            Canvas { context, size in
                // 纸纤维与墨点：用固定种子保证每次绘制一致
                var seed: UInt64 = 0x9E3779B97F4A7C15
                func next() -> Double {
                    seed = seed &* 6364136223846793005 &+ 1442695040888963407
                    return Double((seed >> 33) & 0xFFFFFF) / Double(0xFFFFFF)
                }
                let fibers = 140
                for _ in 0..<fibers {
                    let x = next() * size.width
                    let y = next() * size.height
                    let len = 1.5 + next() * 7.0
                    let alpha = 0.020 + next() * 0.045
                    var path = Path()
                    path.move(to: CGPoint(x: x, y: y))
                    path.addLine(to: CGPoint(x: x + len, y: y + (next() - 0.5) * 1.6))
                    context.stroke(path, with: .color(InkColor.ink.opacity(alpha)), lineWidth: 0.7)
                }
                // 四角淡淡的做旧晕染
                let washColors = [InkColor.gold.opacity(0.05), InkColor.ink.opacity(0.035)]
                for (index, center) in [
                    CGPoint(x: 0, y: 0),
                    CGPoint(x: size.width, y: size.height)
                ].enumerated() {
                    let rect = CGRect(x: center.x - size.width * 0.45,
                                      y: center.y - size.height * 0.35,
                                      width: size.width * 0.9,
                                      height: size.height * 0.7)
                    context.fill(Ellipse().path(in: rect), with: .color(washColors[index % washColors.count]))
                }
            }
            .allowsHitTesting(false)
        }
        .ignoresSafeArea()
    }
}

// MARK: - 卡片

struct InkCardModifier: ViewModifier {
    var padding: CGFloat = 16
    var tint: Color = InkColor.paperRaised

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(tint)
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(InkColor.line.opacity(0.75), lineWidth: 0.8)
                    )
                    .shadow(color: InkColor.ink.opacity(0.06), radius: 8, x: 0, y: 3)
            )
    }
}

extension View {
    func inkCard(padding: CGFloat = 16, tint: Color = InkColor.paperRaised) -> some View {
        modifier(InkCardModifier(padding: padding, tint: tint))
    }
}

// MARK: - 印章

struct SealStamp: View {
    var text: String
    var size: CGFloat = 34
    var color: Color = InkColor.cinnabar

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(color.opacity(0.92))
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .stroke(InkColor.paper.opacity(0.55), lineWidth: 1.2)
                .padding(2.2)
            Text(text)
                .font(.system(size: size * 0.46, weight: .bold, design: .serif))
                .foregroundColor(InkColor.paper)
                .minimumScaleFactor(0.4)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .padding(3)
        }
        .frame(width: size, height: size)
        .rotationEffect(.degrees(-3))
        .shadow(color: color.opacity(0.18), radius: 2, x: 0, y: 1)
    }
}

// MARK: - 页眉

struct InkPageHeader: View {
    var title: String
    var subtitle: String
    var seal: String

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            SealStamp(text: seal, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(InkFont.title(21))
                    .foregroundColor(InkColor.ink)
                Text(subtitle)
                    .font(InkFont.body(11.5))
                    .foregroundColor(InkColor.inkFaint)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 2)
    }
}

// MARK: - 通用小控件

struct InkBadge: View {
    var text: String
    var color: Color = InkColor.inkSoft

    var body: some View {
        Text(text)
            .font(InkFont.label(10.5))
            .foregroundColor(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(
                Capsule().fill(color.opacity(0.10))
                    .overlay(Capsule().stroke(color.opacity(0.32), lineWidth: 0.7))
            )
    }
}

struct InkDivider: View {
    var body: some View {
        Rectangle()
            .fill(
                LinearGradient(colors: [InkColor.line.opacity(0.0), InkColor.line.opacity(0.9), InkColor.line.opacity(0.0)],
                               startPoint: .leading, endPoint: .trailing)
            )
            .frame(height: 1)
    }
}

struct InkSectionTitle: View {
    var title: String
    var hint: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Rectangle()
                .fill(InkColor.cinnabar)
                .frame(width: 3, height: 14)
                .clipShape(RoundedRectangle(cornerRadius: 1.5))
            Text(title)
                .font(InkFont.heading(15))
                .foregroundColor(InkColor.ink)
            if let hint = hint {
                Text(hint)
                    .font(InkFont.body(10.5))
                    .foregroundColor(InkColor.inkFaint)
            }
            Spacer(minLength: 0)
        }
    }
}

/// 键值行
struct InkInfoRow: View {
    var key: String
    var value: String
    var valueColor: Color = InkColor.ink
    var mono: Bool = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text(key)
                .font(InkFont.body(11.5))
                .foregroundColor(InkColor.inkFaint)
                .frame(width: 92, alignment: .leading)
            Text(value)
                .font(mono ? InkFont.mono(11.5) : InkFont.body(12))
                .foregroundColor(valueColor)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 2.5)
    }
}

/// 可复制的等宽文本块
struct InkCodeBlock: View {
    var text: String
    var maxHeight: CGFloat? = nil
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("原文")
                    .font(InkFont.label(10))
                    .foregroundColor(InkColor.inkFaint)
                Spacer()
                Button {
                    UIPasteboard.general.string = text
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { copied = false }
                } label: {
                    Label(copied ? "已复制" : "复制", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(InkFont.label(10.5))
                        .foregroundColor(InkColor.cinnabar)
                }
                .buttonStyle(.plain)
            }
            ScrollView(.vertical, showsIndicators: true) {
                Text(text)
                    .font(InkFont.mono(10.5))
                    .foregroundColor(InkColor.inkSoft)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: maxHeight ?? 220)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(InkColor.paperDeep.opacity(0.55))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(InkColor.lineFaint, lineWidth: 0.7))
        )
    }
}

/// 空态提示
struct InkEmptyState: View {
    var icon: String
    var title: String
    var message: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 26, weight: .light))
                .foregroundColor(InkColor.inkFaint.opacity(0.65))
            Text(title)
                .font(InkFont.heading(13.5))
                .foregroundColor(InkColor.inkSoft)
            Text(message)
                .font(InkFont.body(11))
                .foregroundColor(InkColor.inkFaint)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
        .padding(.horizontal, 12)
    }
}
