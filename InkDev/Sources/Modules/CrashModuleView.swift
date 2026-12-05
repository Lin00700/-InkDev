import SwiftUI


// 报告卡片视图保留在这里，主页面见 CrashStudioView.swift

// MARK: - 报告头

struct CrashHeadlineCard: View {
    let report: CrashReport

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 9) {
                SealStamp(text: "崩", size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(report.appName)
                        .font(InkFont.heading(17))
                        .foregroundColor(InkColor.ink)
                    Text(report.exceptionType + (report.exceptionSubtype == "—" ? "" : " · " + report.exceptionSubtype))
                        .font(InkFont.mono(10))
                        .foregroundColor(InkColor.cinnabar)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }

            if let term = TermLibrary.crashTerm(for: report.exceptionType) {
                TermInline(term: term)
            }

            InkDivider()

            KeyValueGrid(rows: [
                ("格式", report.format),
                ("Bundle", report.bundleID),
                ("版本", "\(report.appVersion) (\(report.buildVersion))"),
                ("系统", report.osVersion),
                ("机型代号", report.deviceModel),
                ("发生时间", report.capturedAt),
                ("启动时间", report.launchedAt),
                ("运行时长", report.uptime),
                ("终止原因", report.termination),
                ("异常代码", report.exceptionCodes)
            ])

            if report.signal != "—" {
                HStack(spacing: 6) {
                    Text("信号")
                        .font(InkFont.body(10.5))
                        .foregroundColor(InkColor.inkFaint)
                    Text(report.signal)
                        .font(InkFont.mono(10))
                        .foregroundColor(InkColor.inkSoft)
                    Spacer(minLength: 0)
                }
            }
        }
        .inkCard()
    }
}

// MARK: - 判读

struct CrashDiagnosisCard: View {
    let report: CrashReport

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                Image(systemName: "stethoscope")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(InkColor.cinnabar)
                Text("人话判读")
                    .font(InkFont.heading(14.5))
                    .foregroundColor(InkColor.ink)
                Spacer(minLength: 0)
            }
            ForEach(report.diagnosis.indices, id: \.self) { index in
                HStack(alignment: .top, spacing: 8) {
                    Text("\(index + 1)")
                        .font(InkFont.label(9.5))
                        .foregroundColor(InkColor.paper)
                        .frame(width: 16, height: 16)
                        .background(Circle().fill(InkColor.cinnabar.opacity(0.8)))
                    Text(report.diagnosis[index])
                        .font(InkFont.body(11.8))
                        .foregroundColor(InkColor.inkSoft)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(InkColor.cinnabar.opacity(0.045))
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .stroke(InkColor.cinnabar.opacity(0.22), lineWidth: 0.8))
        )
    }
}

// MARK: - 崩溃线程

struct CrashThreadCard: View {
    let report: CrashReport

    var body: some View {
        FoldCard(title: "崩溃线程调用栈", subtitle: "最上面一帧通常就是出错位置") {
            if let thread = report.triggeredThread {
                HStack(spacing: 6) {
                    InkBadge(text: "线程 \(thread.index)")
                    if !thread.name.isEmpty {
                        Text(thread.name)
                            .font(InkFont.mono(9.5))
                            .foregroundColor(InkColor.inkFaint)
                    }
                    Spacer(minLength: 0)
                    Text("\(thread.frames.count) 帧")
                        .font(InkFont.body(9.5))
                        .foregroundColor(InkColor.inkFaint)
                }
                if thread.frames.isEmpty {
                    InkNotice(level: .warning, text: "这个线程没有帧信息，日志可能被裁切。")
                }
                ForEach(thread.frames.prefix(14).indices, id: \.self) { index in
                    let frame = thread.frames[index]
                    let linePart = frame.line.map { ":" + String($0) } ?? ""
                    HStack(alignment: .top, spacing: 7) {
                        Text("\(frame.index)")
                            .font(InkFont.mono(9))
                            .foregroundColor(InkColor.inkFaint)
                            .frame(width: 20, alignment: .trailing)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(frame.symbol)
                                .font(InkFont.mono(9.8))
                                .foregroundColor(index == 0 ? InkColor.cinnabar : InkColor.inkSoft)
                                .fixedSize(horizontal: false, vertical: true)
                            HStack(spacing: 4) {
                                Text(frame.imageName)
                                    .font(InkFont.body(8.8))
                                    .foregroundColor(InkColor.inkFaint)
                                if !frame.file.isEmpty {
                                    Text("· " + frame.file + linePart)
                                        .font(InkFont.mono(8.5))
                                        .foregroundColor(InkColor.inkFaint)
                                        .lineLimit(1)
                                }
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 3)
                    if index < min(13, thread.frames.count - 1) {
                        Rectangle().fill(InkColor.lineFaint.opacity(0.4)).frame(height: 0.5)
                    }
                }
                if thread.frames.count > 14 {
                    Text("还有 \(thread.frames.count - 14) 帧，点开「原始日志」看完整内容。")
                        .font(InkFont.body(9.5))
                        .foregroundColor(InkColor.inkFaint)
                        .padding(.top, 3)
                }
            } else {
                Text("没有识别到崩溃线程。")
                    .font(InkFont.body(11))
                    .foregroundColor(InkColor.inkFaint)
            }
        }
    }
}
