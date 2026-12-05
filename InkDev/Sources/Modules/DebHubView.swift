import SwiftUI

/// 「安检」模块：DEB 安检 / 报告中心
struct DebModuleView: View {
    @State private var segment = 0

    var body: some View {
        VStack(spacing: 0) {
            InkSegmentBar(titles: ["DEB 安检", "报告中心"], index: $segment)
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 6)

            Group {
                if segment == 1 {
                    ReportCenterView()
                } else {
                    DebScanView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
