import SwiftUI

// MARK: - 视图模型

final class APILabModel: ObservableObject {
    @Published var draft = APIRequestDraft()
    @Published var response: APILabResponse?
    @Published var history: [APIHistoryEntry] = APIHistoryStore.load()
    @Published var isBusy = false
    @Published var errorMessage: String?

    func send() {
        isBusy = true
        errorMessage = nil
        let snapshot = draft
        APILabService.send(draft: snapshot) { result in
            self.isBusy = false
            self.response = result
            if let error = result.error {
                self.errorMessage = error
            } else {
                APIHistoryStore.append(response: result, requestBody: snapshot.body)
                self.history = APIHistoryStore.load()
            }
        }
    }

    func addHeader() {
        draft.headers.append(APIHeaderField(key: "", value: ""))
    }

    func removeHeader(_ header: APIHeaderField) {
        draft.headers.removeAll { $0.id == header.id }
    }

    func load(_ entry: APIHistoryEntry) {
        draft.method = entry.method
        draft.url = entry.url
        draft.body = entry.requestBody
        response = nil
        errorMessage = nil
    }

    func clearHistory() {
        APIHistoryStore.clear()
        history = []
    }

    func useSample() {
        draft = APIRequestDraft(method: "GET",
                                url: "https://httpbin.org/json",
                                headers: [APIHeaderField(key: "Accept", value: "application/json")],
                                body: "")
    }
}

// MARK: - 页面

struct APILabView: View {
    @StateObject private var model = APILabModel()

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 14) {
                FeatureHeader(seal: "接",
                              title: "API 调试实验室",
                              subtitle: "GET / POST / PUT / DELETE、自定义 Header、JSON 请求体、状态码与耗时、历史记录回放",
                              badge: "按需联网")
                StepGuideView(title: "三步发一个请求", steps: [
                    "填 URL 与方法；不点「发送」不会发起任何请求。",
                    "需要鉴权就加 Header；POST/PUT 可以贴 JSON 请求体。",
                    "结果会显示状态码、毫秒耗时、响应头与格式化后的响应体，并自动进历史。"
                ], footNote: "请求从你的手机直接发出；App 不经过任何中转服务器，也不保存请求中的密钥。")

                requestCard
                if model.isBusy { BusyStrip(text: "正在请求…") }
                if let error = model.errorMessage { InkNotice(level: .danger, text: error) }
                if let response = model.response {
                    responseCard(response)
                }
                historyCard

                GlossaryLink(detail: "HTTP 状态码、Content-Type、Bearer Token…点开看")
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 26)
        }
    }

    private var requestCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Picker("方法", selection: $model.draft.method) {
                    ForEach(HTTPMethod.allCases) { method in
                        Text(method.rawValue).tag(method.rawValue)
                    }
                }
                .pickerStyle(.menu)
                .tint(InkColor.cinnabar)
                TextField("https://api.example.com/v1/items", text: $model.draft.url)
                    .font(InkFont.mono(10))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(7)
                    .background(RoundedRectangle(cornerRadius: 7).fill(InkColor.paperDeep.opacity(0.4)))
            }

            HStack(spacing: 6) {
                Text("Header")
                    .font(InkFont.label(10.5))
                    .foregroundColor(InkColor.inkFaint)
                Spacer(minLength: 0)
                Button {
                    model.addHeader()
                } label: {
                    Label("加一行", systemImage: "plus")
                        .font(InkFont.label(9.5))
                        .foregroundColor(InkColor.cinnabar)
                }
                .buttonStyle(.plain)
            }
            ForEach(model.draft.headers.indices, id: \.self) { index in
                if index < model.draft.headers.count {
                    HStack(spacing: 5) {
                        Toggle("", isOn: headerBinding(index, \.enabled))
                            .labelsHidden()
                            .tint(InkColor.cinnabar)
                        TextField("Key", text: headerBinding(index, \.key))
                            .font(InkFont.mono(9))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(5)
                            .background(RoundedRectangle(cornerRadius: 6).fill(InkColor.paperDeep.opacity(0.4)))
                        TextField("Value", text: headerBinding(index, \.value))
                            .font(InkFont.mono(9))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(5)
                            .background(RoundedRectangle(cornerRadius: 6).fill(InkColor.paperDeep.opacity(0.4)))
                        Button {
                            if index < model.draft.headers.count {
                                model.removeHeader(model.draft.headers[index])
                            }
                        } label: {
                            Image(systemName: "minus.circle")
                                .font(.system(size: 11))
                                .foregroundColor(InkColor.inkFaint)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if model.draft.method != "GET" && model.draft.method != "HEAD" {
                HStack {
                    Text("请求体")
                        .font(InkFont.label(10.5))
                        .foregroundColor(InkColor.inkFaint)
                    Spacer(minLength: 0)
                    Button("格式化 JSON") {
                        model.draft.body = APILabService.pretty(model.draft.body)
                    }
                    .font(InkFont.label(9.5))
                    .foregroundColor(InkColor.cinnabar)
                }
                TextEditor(text: $model.draft.body)
                    .font(InkFont.mono(9.5))
                    .frame(minHeight: 110)
                    .padding(5)
                    .background(RoundedRectangle(cornerRadius: 8).fill(InkColor.paperDeep.opacity(0.35)))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(InkColor.lineFaint, lineWidth: 0.8))
            }

            HStack(spacing: 8) {
                InkTapButton(title: model.isBusy ? "发送中…" : "发送", icon: "paperplane", filled: true) {
                    model.send()
                }
                InkTapButton(title: "示例请求", icon: "sparkles") { model.useSample() }
                Spacer(minLength: 0)
            }
        }
        .inkCard()
    }

    private func responseCard(_ response: APILabResponse) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                SealStamp(text: "应", size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        RiskPill(text: "\(response.status)", color: response.isSuccess ? InkColor.jade : InkColor.cinnabar)
                        Text(response.method)
                            .font(InkFont.label(9.5))
                            .foregroundColor(InkColor.inkFaint)
                    }
                    Text(response.url)
                        .font(InkFont.mono(8.5))
                        .foregroundColor(InkColor.inkFaint)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(String(format: "%.0f ms", response.elapsedMS))
                        .font(InkFont.heading(14))
                        .foregroundColor(InkColor.cinnabar)
                    Text(Humanize.bytes(Int64(response.byteCount)))
                        .font(InkFont.body(8.5))
                        .foregroundColor(InkColor.inkFaint)
                }
            }
            if let error = response.error {
                InkNotice(level: .danger, text: error)
            }
            if !response.contentType.isEmpty {
                Text(response.contentType)
                    .font(InkFont.mono(8.5))
                    .foregroundColor(InkColor.inkFaint)
            }
            if !response.headers.isEmpty {
                FoldCard(title: "响应头", subtitle: "\(response.headers.count) 条", initiallyExpanded: false) {
                    ForEach(response.headers.indices, id: \.self) { index in
                        HStack(alignment: .top, spacing: 6) {
                            Text(response.headers[index].0)
                                .font(InkFont.mono(8.2))
                                .foregroundColor(InkColor.cinnabar)
                                .frame(width: 120, alignment: .leading)
                            Text(response.headers[index].1)
                                .font(InkFont.mono(8.2))
                                .foregroundColor(InkColor.inkSoft)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            InkCodeBlock(text: String(response.body.prefix(30_000)), maxHeight: 320)
        }
        .inkCard()
    }

    private func headerBinding<T>(_ index: Int, _ keyPath: WritableKeyPath<APIHeaderField, T>) -> Binding<T> {
        return Binding(
            get: {
                if index < model.draft.headers.count {
                    return model.draft.headers[index][keyPath: keyPath]
                }
                return APIHeaderField(key: "", value: "")[keyPath: keyPath]
            },
            set: { newValue in
                if index < model.draft.headers.count {
                    model.draft.headers[index][keyPath: keyPath] = newValue
                }
            }
        )
    }

    private var historyCard: some View {
        FoldCard(title: "历史记录", subtitle: "\(model.history.count) 条 · 本机保存", initiallyExpanded: false) {
            if model.history.isEmpty {
                Text("发送过的请求会出现在这里，点一条可以回填地址、方法与请求体。")
                    .font(InkFont.body(9.8))
                    .foregroundColor(InkColor.inkFaint)
            } else {
                ForEach(model.history) { entry in
                    Button {
                        model.load(entry)
                    } label: {
                        HStack(spacing: 6) {
                            RiskPill(text: "\(entry.status)", color: (200..<400).contains(entry.status) ? InkColor.jade : InkColor.ochre)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(entry.method + " " + entry.url)
                                    .font(InkFont.mono(8.5))
                                    .foregroundColor(InkColor.inkSoft)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Text(entry.shortDate + " · " + String(format: "%.0f ms", entry.elapsedMS))
                                    .font(InkFont.body(8))
                                    .foregroundColor(InkColor.inkFaint)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 3)
                    }
                    .buttonStyle(.plain)
                }
                HStack {
                    InkTapButton(title: "清空历史", icon: "trash") { model.clearHistory() }
                    Spacer(minLength: 0)
                }
            }
        }
    }
}

// MARK: - 「探针」模块入口

struct ProbeModuleView: View {
    @State private var segment = 0

    var body: some View {
        VStack(spacing: 0) {
            InkSegmentBar(titles: ["系统监控", "网络 / DNS", "API 实验室"], index: $segment)
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 6)

            Group {
                switch segment {
                case 1:
                    NetworkDiagnosticsView()
                case 2:
                    APILabView()
                default:
                    SystemMonitorView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
