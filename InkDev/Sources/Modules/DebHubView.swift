import SwiftUI

/// 「安检」模块：DEB 安检 / DYLIB 检测 / 报告中心
struct DebModuleView: View {
    @State private var segment = 0

    private let titles = ["DEB 安检", "DYLIB 检测", "报告中心"]

    var body: some View {
        VStack(spacing: 0) {
            InkSegmentBar(titles: titles, index: $segment)
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 6)

            Group {
                if segment == 2 {
                    ReportCenterView()
                } else if segment == 1 {
                    DylibScanView()
                } else {
                    DebScanView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onReceive(InkImportRouter.shared.$pending) { request in
            // 从「文件」App / 全能签用墨匠打开 .dylib 时，直接落到 DYLIB 检测页
            guard let request = request, request.kind == .dylib else { return }
            withAnimation(.easeInOut(duration: 0.16)) { segment = 1 }
        }
    }
}
