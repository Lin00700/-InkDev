import SwiftUI
import UIKit

// MARK: - SF Symbols 浏览器

struct SymbolBrowserView: View {
    /// 名字|中文；用字符串保存，避免超大数组字面量拖慢编译器
    private static let rawList = """
    pencil|铅笔;pencil.tip|笔尖;scribble|涂写;paintbrush|画笔;paintpalette|调色板;highlighter|荧光笔;eraser|橡皮;trash|垃圾桶;doc|文档;doc.text|文本文档;doc.on.doc|复制;folder|文件夹;folder.badge.plus|新建文件夹;tray|收纳盒;archivebox|归档;shippingbox|包裹;externaldrive|外置磁盘;internaldrive|内置磁盘;magnifyingglass|搜索;link|链接;paperclip|回形针;scissors|剪刀;lock|锁;lock.open|解锁;key|钥匙;shield|盾牌;checkmark.shield|安全通过;exclamationmark.shield|安全警告;checkmark.seal|认证;xmark.seal|认证失效;seal|印章;rosette|花结;medal|奖章;star|星;star.fill|实心星;heart|心;bolt|闪电;flame|火焰;drop|水滴;leaf|叶子;camera|相机;photo|照片;video|视频;mic|麦克风;speaker.wave.2|声音;waveform|波形;play|播放;pause|暂停;stop|停止;forward|快进;backward|快退;shuffle|随机;repeat|循环;arrow.clockwise|刷新;arrow.triangle.2.circlepath|同步;square.and.arrow.up|分享;square.and.arrow.down|下载;arrow.down.circle|向下;arrow.up.circle|向上;arrow.left.arrow.right|左右;chevron.left|左;chevron.right|右;chevron.up|上;chevron.down|下;line.3.horizontal|菜单;ellipsis|省略;plus|加;minus|减;xmark|关闭;checkmark|对勾;questionmark.circle|问号;info.circle|信息;exclamationmark.triangle|警告;xmark.octagon|错误;ant|蚂蚁;ladybug|瓢虫;cpu|处理器;memorychip|内存;terminal|终端;chevron.left.forwardslash.chevron.right|代码;curlybraces|花括号;number|数字;textformat|文字格式;textformat.size|字号;character|字符;keyboard|键盘;command|Command;option|Option;shift|Shift;capslock|大写锁定;delete.left|删除;return|回车;globe|地球;wifi|无线;antenna.radiowaves.left.and.right|信号;bluetooth|蓝牙;battery.100|满电;display|显示器;iphone|iPhone;ipad|iPad;laptopcomputer|笔记本;desktopcomputer|台式机;printer|打印机;server.rack|服务器;network|网络;cloud|云;sun.max|太阳;moon|月亮;cloud.rain|下雨;wind|风;snowflake|雪花;thermometer|温度计;gauge|仪表;speedometer|速度表;timer|计时器;clock|时钟;calendar|日历;bell|铃铛;bookmark|书签;tag|标签;flag|旗子;map|地图;location|定位;house|房子;building.2|建筑;cart|购物车;creditcard|银行卡;gift|礼物;envelope|信封;bubble.left|对话;phone|电话;person|人;person.2|两个人;figure.walk|行走;hand.raised|举手;eye|眼睛;ear|耳朵;lightbulb|灯泡;sparkles|闪光;wand.and.stars|魔法棒;crown|皇冠;diamond|钻石;circle|圆;square|方;triangle|三角;hexagon|六边形;app|App;square.grid.2x2|网格;list.bullet|列表
    """

    private var symbols: [(String, String)] {
        return Self.rawList.split(separator: ";").compactMap { item in
            let parts = item.split(separator: "|", maxSplits: 1)
            guard parts.count == 2 else { return nil }
            return (String(parts[0]), String(parts[1]))
        }
    }

    @State private var query = ""
    @State private var copiedName = ""

    private var filtered: [(String, String)] {
        let key = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !key.isEmpty else { return symbols }
        return symbols.filter { $0.0.lowercased().contains(key) || $0.1.contains(query) }
    }

    private let columns = [GridItem(.adaptive(minimum: 76), spacing: 8)]

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundColor(InkColor.inkFaint)
                TextField("搜索图标名或含义，例如 印章 / seal", text: $query)
                    .font(InkFont.body(12))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            .padding(9)
            .background(RoundedRectangle(cornerRadius: 9).fill(InkColor.paperRaised))

            if !copiedName.isEmpty {
                InkNotice(level: .success, text: "已复制：" + copiedName + "  →  Image(systemName: \"" + copiedName + "\")")
            }

            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(filtered.indices, id: \.self) { index in
                    let item = filtered[index]
                    Button {
                        UIPasteboard.general.string = item.0
                        copiedName = item.0
                    } label: {
                        VStack(spacing: 5) {
                            Image(systemName: item.0)
                                .font(.system(size: 20, weight: .regular))
                                .foregroundColor(InkColor.ink)
                                .frame(height: 24)
                            Text(item.1)
                                .font(InkFont.body(8.8))
                                .foregroundColor(InkColor.inkFaint)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(
                            RoundedRectangle(cornerRadius: 9)
                                .fill(InkColor.paperRaised)
                                .overlay(RoundedRectangle(cornerRadius: 9)
                                    .stroke(InkColor.lineFaint, lineWidth: 0.7))
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

// MARK: - URL Scheme 测试

struct SchemeTesterView: View {
    @StateObject private var tester = SchemeTester()
    @State private var input = "shortcuts://"

    var body: some View {
        VStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                Text("要测试的 URL")
                    .font(InkFont.label(11))
                    .foregroundColor(InkColor.inkFaint)
                TextField("shortcuts://", text: $input)
                    .font(InkFont.mono(12))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 9).fill(InkColor.paperDeep.opacity(0.35)))
                HStack(spacing: 8) {
                    InkTapButton(title: "测试拉起", icon: "arrow.up.right.square", filled: true) {
                        tester.test(input)
                    }
                    InkTapButton(title: "清空历史", icon: "trash") {
                        tester.clear()
                    }
                    Spacer(minLength: 0)
                }
            }
            .inkCard()

            InkNotice(level: .info, text: tester.lastMessage)

            VStack(alignment: .leading, spacing: 6) {
                InkSectionTitle(title: "常用 Scheme", hint: "点了直接填")
                FlowRow(items: SchemeTester.common.map { $0.0 }) { value in
                    input = value
                    tester.test(value)
                }
            }
            .inkCard()

            if !tester.records.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    InkSectionTitle(title: "历史记录", hint: "\(tester.records.count) 条")
                    ForEach(tester.records.indices, id: \.self) { index in
                        let record = tester.records[index]
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: record.opened ? "checkmark.circle" : "xmark.circle")
                                .font(.system(size: 12))
                                .foregroundColor(record.opened ? InkColor.jade : InkColor.cinnabar)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(record.value)
                                    .font(InkFont.mono(10))
                                    .foregroundColor(InkColor.inkSoft)
                                    .lineLimit(1)
                                Text(Humanize.shortDate(record.date) + " · " + record.note)
                                    .font(InkFont.body(9))
                                    .foregroundColor(InkColor.inkFaint)
                                    .lineLimit(2)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 3)
                    }
                }
                .inkCard()
            }

            HStack {
                TermChipKey(key: "url-scheme")
                Spacer(minLength: 0)
            }
        }
    }
}

/// 简易自动换行标签行
struct FlowRow: View {
    var items: [String]
    var onTap: (String) -> Void

    private let columns = [GridItem(.adaptive(minimum: 92), spacing: 6)]

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 6) {
            ForEach(items.indices, id: \.self) { index in
                Button {
                    onTap(items[index])
                } label: {
                    Text(items[index])
                        .font(InkFont.mono(9.5))
                        .foregroundColor(InkColor.inkSoft)
                        .lineLimit(1)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 5)
                        .frame(maxWidth: .infinity)
                        .background(
                            RoundedRectangle(cornerRadius: 7)
                                .fill(InkColor.paperDeep.opacity(0.4))
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - 字体实验室

struct FontLabView: View {
    @State private var info: FontPreviewInfo?
    @State private var errorMessage = ""
    @State private var sampleText = "永和九年，岁在癸丑，暮春之初。\nThe quick brown fox 123"

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                FileImportButton(kind: .font, label: "导入字体") { url in
                    load(url: url)
                }
                Spacer(minLength: 0)
            }

            if !errorMessage.isEmpty {
                InkNotice(level: .danger, text: errorMessage)
            }

            if let info = info {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        InkBadge(text: info.fileName)
                        StatusPill(text: info.registered ? "已注册" : "未注册", ok: info.registered)
                        Spacer(minLength: 0)
                    }
                    KeyValueGrid(rows: [
                        ("PostScript 名", info.postScriptName),
                        ("全名", info.fullName),
                        ("家族", info.familyName),
                        ("字重 / 风格", info.styleName),
                        ("字形数量", "\(info.glyphCount)"),
                        ("文件大小", Humanize.byteString(UInt64(info.fileSize)))
                    ])
                    Button {
                        UIPasteboard.general.string = info.postScriptName
                    } label: {
                        Label("复制 PostScript 名", systemImage: "doc.on.doc")
                            .font(InkFont.label(10.5))
                            .foregroundColor(InkColor.cinnabar)
                    }
                    .buttonStyle(.plain)
                    Text(info.registerMessage)
                        .font(InkFont.body(10))
                        .foregroundColor(InkColor.inkFaint)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .inkCard()

                VStack(alignment: .leading, spacing: 8) {
                    Text("真机渲染预览")
                        .font(InkFont.label(11))
                        .foregroundColor(InkColor.inkFaint)
                    Text(sampleText)
                        .font(.custom(info.postScriptName, size: 34))
                        .foregroundColor(InkColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Divider()
                    Text(sampleText)
                        .font(.custom(info.postScriptName, size: 20))
                        .foregroundColor(InkColor.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                    Divider()
                    Text("ABCDEFGHIJKLM abcdefghijk 0123456789 ！？，。")
                        .font(.custom(info.postScriptName, size: 14))
                        .foregroundColor(InkColor.inkFaint)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .inkCard()

                TextEditor(text: $sampleText)
                    .font(InkFont.body(12))
                    .scrollContentBackground(.hidden)
                    .frame(height: 70)
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 9).fill(InkColor.paperDeep.opacity(0.3)))
            } else {
                InkSectionTitle(title: "字体文件里有什么", hint: "导入后显示")
                Text("导入 .ttf / .otf 后，这里会读出它真正的 PostScript 名、家族、字形数量，并用三种字号渲染同一段文字。")
                    .font(InkFont.body(11.5))
                    .foregroundColor(InkColor.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
                InkNotice(level: .info, text: "iOS 不允许安装字体到系统；本工具只在当前 App 内注册使用。")
                HStack {
                    TermChipKey(key: "postscript-name")
                    Spacer(minLength: 0)
                }
            }
        }
        .onAppear { consumeExternalImport() }
        .onReceive(InkImportRouter.shared.$pending) { _ in consumeExternalImport() }
    }

    /// 从外部打开的 .ttf / .otf / .ttc
    private func consumeExternalImport() {
        guard let request = InkImportRouter.shared.pending, request.kind == .font else { return }
        InkImportRouter.shared.consume(request)
        load(url: request.url)
    }

    private func load(url: URL) {
        let result = FontLaboratory.load(url: url)
        if let info = result.info {
            self.info = info
            errorMessage = ""
        } else {
            errorMessage = result.error ?? "字体加载失败。"
        }
    }
}

// MARK: - 屏幕与安全区

struct ScreenLabView: View {
    @State private var snapshot: DeviceSnapshot?

    var body: some View {
        VStack(spacing: 12) {
            if let snapshot = snapshot {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        SealStamp(text: "屏", size: 32, color: InkColor.gold)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(snapshot.marketingName)
                                .font(InkFont.heading(15))
                                .foregroundColor(InkColor.ink)
                            Text(snapshot.modelIdentifier + " · " + snapshot.systemName + " " + snapshot.systemVersion)
                                .font(InkFont.body(10))
                                .foregroundColor(InkColor.inkFaint)
                        }
                        Spacer(minLength: 0)
                    }
                    FactStrip(items: [
                        ("逻辑点", String(format: "%.0f×%.0f", snapshot.screenPoints.width, snapshot.screenPoints.height)),
                        ("物理像素", String(format: "%.0f×%.0f", snapshot.screenPixels.width, snapshot.screenPixels.height)),
                        ("倍率", String(format: "%.0fx", snapshot.scale))
                    ])
                }
                .inkCard()

                SafeAreaDiagram(insets: snapshot.safeArea,
                                points: snapshot.screenPoints,
                                pixels: snapshot.screenPixels,
                                scale: snapshot.scale)

                VStack(alignment: .leading, spacing: 4) {
                    InkSectionTitle(title: "读数明细")
                    KeyValueGrid(rows: [
                        ("上安全区", String(format: "%.1f pt", snapshot.safeArea.top)),
                        ("下安全区", String(format: "%.1f pt", snapshot.safeArea.bottom)),
                        ("左安全区", String(format: "%.1f pt", snapshot.safeArea.left)),
                        ("右安全区", String(format: "%.1f pt", snapshot.safeArea.right)),
                        ("主屏亮度", String(format: "%.0f%%", snapshot.brightness * 100)),
                        ("低电量模式", snapshot.lowPowerMode ? "已开启" : "关闭")
                    ])
                }
                .inkCard()

                HStack {
                    TermChipKey(key: "safe-area")
                    TermChipKey(key: "point-scale")
                    Spacer(minLength: 0)
                }
            } else {
                ProgressView().tint(InkColor.cinnabar)
            }
        }
        .onAppear {
            snapshot = DeviceInfo.snapshot()
        }
    }
}

struct SafeAreaDiagram: View {
    let insets: UIEdgeInsets
    let points: CGSize
    let pixels: CGSize
    let scale: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            InkSectionTitle(title: "安全区示意", hint: "灰色为不可用区域")
            GeometryReader { proxy in
                let width = proxy.size.width
                let height = width * (points.height / max(points.width, 1))
                let topRatio = CGFloat(insets.top) / max(points.height, 1)
                let bottomRatio = CGFloat(insets.bottom) / max(points.height, 1)
                ZStack(alignment: .top) {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(InkColor.paperRaised)
                        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .stroke(InkColor.line, lineWidth: 1))
                    VStack(spacing: 0) {
                        Rectangle()
                            .fill(InkColor.ink.opacity(0.10))
                            .frame(height: max(14, height * topRatio))
                            .overlay(
                                Text(String(format: "顶部 %.0f pt", insets.top))
                                    .font(InkFont.body(9))
                                    .foregroundColor(InkColor.inkFaint)
                            )
                        Rectangle()
                            .fill(InkColor.jade.opacity(0.06))
                            .overlay(
                                Text("可用内容区")
                                    .font(InkFont.body(9))
                                    .foregroundColor(InkColor.jade.opacity(0.8))
                            )
                        Rectangle()
                            .fill(InkColor.ink.opacity(0.10))
                            .frame(height: max(14, height * bottomRatio))
                            .overlay(
                                Text(String(format: "底部 %.0f pt", insets.bottom))
                                    .font(InkFont.body(9))
                                    .foregroundColor(InkColor.inkFaint)
                            )
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
                .frame(height: height)
            }
            .frame(height: 240)
            Text("逻辑点 \(String(format: "%.0f", points.width))×\(String(format: "%.0f", points.height)) → 实际像素 \(String(format: "%.0f", pixels.width))×\(String(format: "%.0f", pixels.height))（\(String(format: "%.0fx", scale))）")
                .font(InkFont.mono(9.5))
                .foregroundColor(InkColor.inkFaint)
        }
        .inkCard()
    }
}

// MARK: - 震动实验室

struct HapticLabView: View {
    @StateObject private var lab = HapticLab()

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                StatusPill(text: lab.supported ? "支持 CoreHaptics" : "无马达 / 不支持", ok: lab.supported)
                Spacer(minLength: 0)
                Text(lab.status)
                    .font(InkFont.body(9.5))
                    .foregroundColor(InkColor.inkFaint)
                    .lineLimit(2)
                    .multilineTextAlignment(.trailing)
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 9).fill(InkColor.paperRaised))

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8)], spacing: 8) {
                ForEach(HapticPreset.all.indices, id: \.self) { index in
                    let preset = HapticPreset.all[index]
                    Button {
                        lab.play(preset)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(preset.name)
                                .font(InkFont.label(12))
                                .foregroundColor(InkColor.ink)
                            Text(preset.detail)
                                .font(InkFont.body(8.8))
                                .foregroundColor(InkColor.inkFaint)
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                            HapticWaveform(steps: preset.steps, height: 22)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(9)
                        .background(
                            RoundedRectangle(cornerRadius: 10)
                                .fill(InkColor.paperRaised)
                                .overlay(RoundedRectangle(cornerRadius: 10)
                                    .stroke(InkColor.lineFaint, lineWidth: 0.7))
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            if !lab.lastPresetName.isEmpty {
                InkNotice(level: .info, text: "上一次播放：「" + lab.lastPresetName + "」。如果手机没反应，确认静音开关没关（震动不受静音影响，但低电量模式可能减少反馈）。")
            }

            VStack(alignment: .leading, spacing: 8) {
                InkSectionTitle(title: "系统冲击反馈", hint: "UIImpactFeedbackGenerator")
                HStack(spacing: 7) {
                    ImpactButton(title: "轻", style: .light, lab: lab)
                    ImpactButton(title: "中", style: .medium, lab: lab)
                    ImpactButton(title: "重", style: .heavy, lab: lab)
                    ImpactButton(title: "柔", style: .soft, lab: lab)
                    ImpactButton(title: "硬", style: .rigid, lab: lab)
                }
            }
            .inkCard()

            HStack {
                TermChipKey(key: "haptics")
                Spacer(minLength: 0)
            }
        }
    }
}

struct ImpactButton: View {
    var title: String
    var style: UIImpactFeedbackGenerator.FeedbackStyle
    let lab: HapticLab

    var body: some View {
        Button {
            lab.systemImpact(style)
        } label: {
            Text(title)
                .font(InkFont.label(12))
                .foregroundColor(InkColor.cinnabar)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(InkColor.cinnabar.opacity(0.08))
                )
        }
        .buttonStyle(.plain)
    }
}

struct HapticWaveform: View {
    let steps: [HapticStep]
    var height: CGFloat

    var body: some View {
        GeometryReader { proxy in
            let total = max(0.2, (steps.map { $0.delay + max(0.06, $0.duration) }.max() ?? 0.2))
            ZStack(alignment: .bottomLeading) {
                ForEach(steps.indices, id: \.self) { index in
                    let step = steps[index]
                    let x = proxy.size.width * CGFloat(step.delay / total)
                    let w = max(2, proxy.size.width * CGFloat(max(0.06, step.duration) / total))
                    Capsule()
                        .fill(InkColor.cinnabar.opacity(0.35 + 0.55 * step.intensity))
                        .frame(width: w - 1.5, height: height * CGFloat(0.35 + 0.65 * step.intensity))
                        .offset(x: x)
                }
            }
        }
        .frame(height: height)
    }
}
