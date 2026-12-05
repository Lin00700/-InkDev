import SwiftUI

/// 「透视」模块：单包 / 安全扫描 / Mach-O / 双包对比
struct IPAModuleView: View {
    @StateObject private var model = IPAViewModel()
    @State private var segment = 0

    private let titles = ["单包", "安全扫描", "Mach-O", "双包对比"]

    var body: some View {
        VStack(spacing: 0) {
            InkSegmentBar(titles: titles, index: $segment)
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 6)

            Group {
                switch segment {
                case 1:
                    SecurityScanView(ipaModel: model)
                case 2:
                    MachOStudioView(ipaModel: model)
                case 3:
                    IPADiffView()
                default:
                    IPASingleView(model: model)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onReceive(InkImportRouter.shared.$pending) { request in
            if let request = request, request.kind == .ipa {
                segment = 0
            }
        }
    }
}
