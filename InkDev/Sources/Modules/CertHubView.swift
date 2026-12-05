import SwiftUI

/// 「验签」模块：单份验签 / 多份对比
struct CertModuleView: View {
    @State private var segment = 0

    var body: some View {
        VStack(spacing: 0) {
            InkSegmentBar(titles: ["单份验签", "多份对比"], index: $segment)
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 6)

            Group {
                if segment == 1 {
                    SigningCenterView()
                } else {
                    CertSingleView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
