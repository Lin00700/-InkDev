import SwiftUI

/// 「工坊」模块：配置编辑 / SQLite / 文件管理
struct FormatModuleView: View {
    @State private var segment = 0

    var body: some View {
        VStack(spacing: 0) {
            InkSegmentBar(titles: ["配置编辑", "SQLite", "文件管理"], index: $segment)
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 6)

            Group {
                switch segment {
                case 1:
                    SQLiteStudioView()
                case 2:
                    ContainerFileView()
                default:
                    ConfigStudioView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
