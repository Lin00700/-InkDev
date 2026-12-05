import SwiftUI

// MARK: - 容器条目

struct ContainerItem: Identifiable {
    let id = UUID()
    let name: String
    let url: URL
    let kind: String
    let files: [String: Int]
    let zip: ZipArchive?
    let debEntries: [DebTarEntry]?

    var totalSize: Int { files.values.reduce(0, +) }
    var fileCount: Int { files.count }
}

// MARK: - 视图模型

final class ContainerFileModel: ObservableObject {
    @Published var items: [ContainerItem] = []
    @Published var selectedID: UUID?
    @Published var query = ""
    @Published var hashes: [FileHashResult] = []
    @Published var duplicates: [DuplicateGroup] = []
    @Published var isBusy = false
    @Published var hashProgress = ""
    @Published var errorMessage: String?
    @Published var statusMessage: String?
    @Published var preview: (title: String, text: String)?

    var current: ContainerItem? {
        if let id = selectedID, let item = items.first(where: { $0.id == id }) { return item }
        return items.first
    }

    var rows: [ContainerFileRow] {
        guard let current = current else { return [] }
        let filtered: [String: Int]
        let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
        if needle.isEmpty {
            filtered = current.files
        } else {
            filtered = current.files.filter { $0.key.lowercased().contains(needle) }
        }
        return ContainerTool.rows(files: filtered)
    }

    var ranking: [(String, Int)] {
        guard let current = current else { return [] }
        return ContainerTool.sizeRanking(files: current.files, limit: 30)
    }

    // MARK: 导入

    func add(urls: [URL]) {
        isBusy = true
        errorMessage = nil
        DispatchQueue.global(qos: .userInitiated).async {
            var newItems: [ContainerItem] = []
            var failures: [String] = []
            for url in urls {
                guard let data = FileStore.data(url) else {
                    failures.append(url.lastPathComponent)
                    continue
                }
                let ext = url.pathExtension.lowercased()
                if ext == "deb" {
                    let parsed = DebArchive.parse(data: data)
                    if let archive = parsed.archive {
                        var files: [String: Int] = [:]
                        for entry in archive.dataEntries where entry.isRegular {
                            files[entry.path] = entry.size
                        }
                        for entry in archive.controlEntries where entry.isRegular {
                            files["(control)" + entry.path] = entry.size
                        }
                        newItems.append(ContainerItem(name: url.lastPathComponent, url: url, kind: "DEB",
                                                      files: files, zip: nil, debEntries: archive.dataEntries + archive.controlEntries))
                    } else {
                        failures.append(url.lastPathComponent)
                    }
                } else if let zip = ZipArchive(data: data) {
                    var files: [String: Int] = [:]
                    for entry in zip.entries where !entry.isDirectory {
                        files[entry.name] = Int(entry.uncompressedSize)
                    }
                    newItems.append(ContainerItem(name: url.lastPathComponent, url: url,
                                                  kind: ext == "ipa" ? "IPA" : "ZIP",
                                                  files: files, zip: zip, debEntries: nil))
                } else {
                    failures.append(url.lastPathComponent)
                }
            }
            DispatchQueue.main.async {
                self.isBusy = false
                self.items.append(contentsOf: newItems)
                if self.selectedID == nil { self.selectedID = newItems.first?.id }
                if !failures.isEmpty {
                    self.errorMessage = "这些文件不是 ZIP / IPA / DEB：" + failures.joined(separator: "、")
                }
                self.hashes = []
                self.duplicates = []
            }
        }
    }

    // MARK: 哈希

    func computeHashes() {
        guard let current = current else { return }
        isBusy = true
        hashProgress = "正在计算 SHA-256…"
        hashes = []
        duplicates = []
        DispatchQueue.global(qos: .userInitiated).async {
            var results: [FileHashResult] = []
            if let zip = current.zip, let data = FileStore.data(current.url) {
                results = ContainerHashing.hashFiles(data: data, archive: zip, limit: 500)
            } else if let entries = current.debEntries {
                for entry in entries where entry.isRegular {
                    guard let data = entry.data else { continue }
                    results.append(FileHashResult(path: entry.path,
                                                  size: data.count,
                                                  sha256: SHA256Digest.hash(data)))
                    if results.count >= 500 { break }
                }
            }
            let groups = ContainerHashing.duplicates(in: results)
            DispatchQueue.main.async {
                self.isBusy = false
                self.hashProgress = ""
                self.hashes = results
                self.duplicates = groups
                self.statusMessage = "已计算 \(results.count) 个文件的 SHA-256，发现 \(groups.count) 组重复。"
            }
        }
    }

    // MARK: 预览 / 导出

    func previewFile(_ path: String) {
        guard let current = current else { return }
        isBusy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let data = self.data(for: path, in: current)
            DispatchQueue.main.async {
                self.isBusy = false
                guard let data = data else {
                    self.errorMessage = "读不出这个文件。"
                    return
                }
                let text: String
                if let utf8 = String(data: data.prefix(120_000), encoding: .utf8) {
                    text = utf8
                } else if let latin = String(data: data.prefix(4000), encoding: .isoLatin1) {
                    text = "（二进制，仅显示前 4 KB 的可打印近似）\n" + latin
                } else {
                    text = "（二进制，\(Humanize.byteString(UInt64(data.count)))）\n" + data.hexPreview
                }
                self.preview = (title: path, text: text)
            }
        }
    }

    private func data(for path: String, in item: ContainerItem) -> Data? {
        if let zip = item.zip {
            guard let entry = zip.entry(named: path) else { return nil }
            return zip.extract(entry)
        }
        if let entries = item.debEntries {
            let realPath = path.hasPrefix("(control)") ? String(path.dropFirst("(control)".count)) : path
            return entries.first { $0.path == realPath }?.data
        }
        return nil
    }

    func exportFile(_ path: String) {
        guard let current = current, let data = data(for: path, in: current) else {
            errorMessage = "读不出这个文件。"
            return
        }
        let name = path.components(separatedBy: "/").last ?? "导出文件"
        if let url = FileStore.writeExport(name: name, data: data) {
            statusMessage = "已导出：\(url.lastPathComponent)（\(Humanize.byteString(UInt64(data.count)))）"
        } else {
            errorMessage = "写入导出目录失败。"
        }
    }

    func exportAll() {
        guard let current = current else { return }
        isBusy = true
        DispatchQueue.global(qos: .userInitiated).async {
            var entries: [(String, Data)] = []
            var total = 0
            for path in current.files.keys.sorted() {
                guard total < 120 * 1024 * 1024 else { break }
                guard let data = self.data(for: path, in: current) else { continue }
                entries.append((path.replacingOccurrences(of: "(control)", with: "Control/"), data))
                total += data.count
            }
            let zipData = SimpleZipWriter.archive(entries: entries.map { (name: $0.0, data: $0.1) })
            DispatchQueue.main.async {
                self.isBusy = false
                if let url = FileStore.writeExport(name: "解包-" + current.name + ".zip", data: zipData) {
                    self.statusMessage = "已打包导出：\(url.lastPathComponent)（\(entries.count) 个文件）"
                } else {
                    self.errorMessage = "打包写入失败。"
                }
            }
        }
    }

    func remove(_ item: ContainerItem) {
        items.removeAll { $0.id == item.id }
        if selectedID == item.id { selectedID = items.first?.id }
        hashes = []
        duplicates = []
    }

    func clear() {
        items = []
        selectedID = nil
        hashes = []
        duplicates = []
        statusMessage = nil
        errorMessage = nil
    }
}

// MARK: - 页面

struct ContainerFileView: View {
    @StateObject private var model = ContainerFileModel()

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 14) {
                FeatureHeader(seal: "文",
                              title: "IPA / DEB 文件管理器",
                              subtitle: "多容器批量导入、目录树、体积排行、SHA-256、重复文件检测、单文件与整包导出",
                              badge: "批量")
                StepGuideView(title: "能做什么", steps: [
                    "一次选多个 .ipa / .zip / .deb，逐个浏览内部文件。",
                    "按目录树或体积排行找大文件；点文件名预览文本，导出单个文件。",
                    "算 SHA-256 检测重复资源，整包可以按原路径打包成 ZIP 导出。"
                ])

                HStack(spacing: 8) {
                    MultiFileImportButton(label: "导入多个容器") { urls in
                        model.add(urls: urls)
                    }
                    Spacer(minLength: 0)
                    FileImportButton(kind: .ipa, label: "导入 .ipa", systemImage: "shippingbox") { url in
                        model.add(urls: [url])
                    }
                }

                if model.isBusy { BusyStrip(text: model.hashProgress.isEmpty ? "正在读取容器…" : model.hashProgress) }
                if let error = model.errorMessage { InkNotice(level: .danger, text: error) }
                if let status = model.statusMessage { InkNotice(level: .info, text: status) }

                if !model.items.isEmpty {
                    containerPicker
                    if let current = model.current {
                        overview(current)
                        rankingCard
                        treeCard
                        hashCard
                    }
                } else if !model.isBusy {
                    InkEmptyState(icon: "folder", title: "还没有容器",
                                  message: "导入 IPA / ZIP / DEB，或用「单包」里已导入的包（需要在单包页重新选一次）。")
                }

                GlossaryLink(detail: "SHA-256、压缩率、重复文件、Payload 目录…点开看")
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 26)
        }
        .sheet(item: Binding(
            get: { model.preview.map { PreviewPayload(title: $0.title, text: $0.text) } },
            set: { if $0 == nil { model.preview = nil } }
        )) { payload in
            NavigationStack {
                ScrollView {
                    Text(payload.text)
                        .font(InkFont.mono(9.5))
                        .foregroundColor(InkColor.inkSoft)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                }
                .background(PaperBackground())
                .navigationTitle(payload.title.components(separatedBy: "/").last ?? "预览")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("关闭") { model.preview = nil }
                    }
                }
            }
        }
    }

    private struct PreviewPayload: Identifiable {
        let id = UUID()
        let title: String
        let text: String
    }

    private var containerPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(model.items) { item in
                    Button {
                        model.selectedID = item.id
                        model.hashes = []
                        model.duplicates = []
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                Text(item.kind)
                                    .font(InkFont.label(8))
                                    .foregroundColor(InkColor.gold)
                                Text(item.name)
                                    .font(InkFont.mono(9))
                                    .lineLimit(1)
                            }
                            .foregroundColor(model.current?.id == item.id ? InkColor.paper : InkColor.ink)
                            Text("\(item.fileCount) 文件 · \(Humanize.byteString(UInt64(item.totalSize)))")
                                .font(InkFont.body(8))
                                .foregroundColor(model.current?.id == item.id ? InkColor.paper.opacity(0.8) : InkColor.inkFaint)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(model.current?.id == item.id ? InkColor.cinnabar : InkColor.paperRaised)
                                .overlay(RoundedRectangle(cornerRadius: 8)
                                    .stroke(model.current?.id == item.id ? Color.clear : InkColor.lineFaint, lineWidth: 0.7))
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func overview(_ item: ContainerItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                SealStamp(text: "包", size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name)
                        .font(InkFont.heading(15))
                        .foregroundColor(InkColor.ink)
                        .lineLimit(1)
                    Text("\(item.fileCount) 个文件 · 解压后 \(Humanize.byteString(UInt64(item.totalSize)))")
                        .font(InkFont.body(9.5))
                        .foregroundColor(InkColor.inkFaint)
                }
                Spacer(minLength: 0)
                Button {
                    model.remove(item)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11))
                        .foregroundColor(InkColor.inkFaint)
                }
                .buttonStyle(.plain)
            }
            HStack(spacing: 8) {
                InkTapButton(title: "计算哈希", icon: "number") { model.computeHashes() }
                InkTapButton(title: "整包导出", icon: "square.and.arrow.down") { model.exportAll() }
                Spacer(minLength: 0)
            }
        }
        .inkCard()
    }

    private var rankingCard: some View {
        FoldCard(title: "体积排行", subtitle: "前 \(model.ranking.count) 个", initiallyExpanded: false) {
            let maxSize = model.ranking.first?.1 ?? 1
            ForEach(model.ranking.map { CountItem(name: $0.0, count: $0.1) }) { item in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(item.name)
                            .font(InkFont.mono(8.6))
                            .foregroundColor(InkColor.inkSoft)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 0)
                        Text(Humanize.byteString(UInt64(item.count)))
                            .font(InkFont.body(8.5))
                            .foregroundColor(InkColor.inkFaint)
                    }
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(InkColor.lineFaint.opacity(0.5))
                            Capsule().fill(InkColor.cinnabar.opacity(0.5))
                                .frame(width: max(2, proxy.size.width * CGFloat(item.count) / CGFloat(max(1, maxSize))))
                        }
                    }
                    .frame(height: 4)
                }
                .padding(.vertical, 2)
            }
        }
    }

    private var treeCard: some View {
        FoldCard(title: "目录树", subtitle: "\(model.rows.count) 行") {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 10))
                    .foregroundColor(InkColor.inkFaint)
                TextField("搜索路径", text: $model.query)
                    .font(InkFont.body(10.5))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            .padding(7)
            .background(RoundedRectangle(cornerRadius: 8).fill(InkColor.paperDeep.opacity(0.4)))

            ForEach(model.rows.prefix(400)) { row in
                HStack(spacing: 5) {
                    Text(String(repeating: "  ", count: min(row.depth, 10)) + (row.isDirectory ? "▸ " : "· "))
                        .font(InkFont.mono(8.2))
                        .foregroundColor(InkColor.line)
                    Image(systemName: row.isDirectory ? "folder" : "doc")
                        .font(.system(size: 8.5))
                        .foregroundColor(row.isDirectory ? InkColor.gold : InkColor.inkFaint)
                    Text(row.name)
                        .font(InkFont.mono(8.6))
                        .foregroundColor(row.isDirectory ? InkColor.ink : InkColor.inkSoft)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    if !row.isDirectory {
                        Text(Humanize.byteString(UInt64(row.size)))
                            .font(InkFont.body(8.2))
                            .foregroundColor(InkColor.inkFaint)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    if !row.isDirectory { model.previewFile(row.path) }
                }
            }
            Text("点文件名预览；预览页右上角可关闭。")
                .font(InkFont.body(8.5))
                .foregroundColor(InkColor.inkFaint)
        }
    }

    private var hashCard: some View {
        FoldCard(title: "SHA-256 与重复文件", subtitle: model.hashes.isEmpty ? "还没计算" : "\(model.hashes.count) 个文件", initiallyExpanded: false) {
            if model.hashes.isEmpty {
                Text("点上方「计算哈希」。大包会花几秒，结果只保存在内存。")
                    .font(InkFont.body(9.8))
                    .foregroundColor(InkColor.inkFaint)
            } else {
                if model.duplicates.isEmpty {
                    InkNotice(level: .success, text: "没有发现内容完全相同的重复文件。")
                } else {
                    ForEach(model.duplicates) { group in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                RiskPill(text: "\(group.files.count) 份重复", color: InkColor.ochre)
                                Spacer(minLength: 0)
                                Text("可省 \(Humanize.byteString(UInt64(group.wastedBytes)))")
                                    .font(InkFont.body(8.5))
                                    .foregroundColor(InkColor.inkFaint)
                            }
                            ForEach(group.files) { file in
                                Text(file.path)
                                    .font(InkFont.mono(8.2))
                                    .foregroundColor(InkColor.inkSoft)
                                    .lineLimit(1)
                            }
                        }
                        .padding(.vertical, 3)
                    }
                }
                ForEach(model.hashes.prefix(40)) { file in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(file.path)
                            .font(InkFont.mono(8.2))
                            .foregroundColor(InkColor.inkSoft)
                            .lineLimit(1)
                        Text(file.sha256)
                            .font(InkFont.mono(7.8))
                            .foregroundColor(InkColor.inkFaint)
                            .textSelection(.enabled)
                    }
                    .padding(.vertical, 1.5)
                }
            }
        }
    }
}
