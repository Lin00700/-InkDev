import Foundation

// MARK: - 模型

enum HTTPMethod: String, CaseIterable, Identifiable {
    case get = "GET"
    case post = "POST"
    case put = "PUT"
    case delete = "DELETE"
    case patch = "PATCH"
    case head = "HEAD"

    var id: String { rawValue }
}

struct APIHeaderField: Identifiable, Codable, Hashable {
    var id = UUID()
    var key: String
    var value: String
    var enabled: Bool = true
}

struct APIRequestDraft: Codable {
    var method: String = "GET"
    var url: String = "https://httpbin.org/get"
    var headers: [APIHeaderField] = [APIHeaderField(key: "Accept", value: "application/json")]
    var body: String = ""
}

struct APILabResponse: Identifiable {
    let id = UUID()
    let date: Date
    let method: String
    let url: String
    let status: Int
    let elapsedMS: Double
    let headers: [(String, String)]
    let body: String
    let contentType: String
    let byteCount: Int
    let error: String?

    var isSuccess: Bool { error == nil && (200..<400).contains(status) }
}

struct APIHistoryEntry: Identifiable, Codable {
    let id: UUID
    let date: Date
    let method: String
    let url: String
    let status: Int
    let elapsedMS: Double
    let requestBody: String
    let responseBody: String
    let contentType: String

    var shortDate: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "MM-dd HH:mm:ss"
        return formatter.string(from: date)
    }
}

// MARK: - 发送

enum APILabService {

    static func send(draft: APIRequestDraft, timeout: TimeInterval = 30,
                     completion: @escaping (APILabResponse) -> Void) {
        let trimmedURL = draft.url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmedURL), let scheme = url.scheme,
              scheme == "http" || scheme == "https" else {
            completion(APILabResponse(date: Date(), method: draft.method, url: trimmedURL,
                                      status: 0, elapsedMS: 0, headers: [], body: "",
                                      contentType: "", byteCount: 0,
                                      error: "URL 不合法：需要以 http:// 或 https:// 开头。"))
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = draft.method
        request.timeoutInterval = timeout
        for header in draft.headers where header.enabled {
            let key = header.key.trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty else { continue }
            request.setValue(header.value, forHTTPHeaderField: key)
        }
        if !draft.body.isEmpty && draft.method != "GET" && draft.method != "HEAD" {
            request.httpBody = Data(draft.body.utf8)
            if request.value(forHTTPHeaderField: "Content-Type") == nil {
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            }
        }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        let session = URLSession(configuration: configuration)
        let started = Date()
        session.dataTask(with: request) { data, response, error in
            let elapsed = Date().timeIntervalSince(started) * 1000
            DispatchQueue.main.async {
                session.finishTasksAndInvalidate()
                if let error = error {
                    completion(APILabResponse(date: Date(), method: draft.method, url: trimmedURL,
                                              status: 0, elapsedMS: elapsed, headers: [], body: "",
                                              contentType: "", byteCount: 0,
                                              error: error.localizedDescription))
                    return
                }
                let http = response as? HTTPURLResponse
                var headers: [(String, String)] = []
                if let all = http?.allHeaderFields {
                    for (key, value) in all {
                        headers.append((String(describing: key), String(describing: value)))
                    }
                    headers.sort { $0.0.lowercased() < $1.0.lowercased() }
                }
                let raw = data ?? Data()
                let text = String(data: raw, encoding: .utf8) ?? "<\(raw.count) 字节二进制>"
                completion(APILabResponse(date: Date(),
                                          method: draft.method,
                                          url: trimmedURL,
                                          status: http?.statusCode ?? 0,
                                          elapsedMS: elapsed,
                                          headers: headers,
                                          body: pretty(text),
                                          contentType: http?.value(forHTTPHeaderField: "Content-Type") ?? "",
                                          byteCount: raw.count,
                                          error: nil))
            }
        }.resume()
    }

    static func pretty(_ text: String) -> String {
        guard let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              let prettyData = try? JSONSerialization.data(withJSONObject: object,
                                                           options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
              let prettyText = String(data: prettyData, encoding: .utf8) else {
            return text
        }
        return prettyText
    }
}

// MARK: - 历史记录

enum APIHistoryStore {
    private static let key = "apiHistory.v1"

    static func load() -> [APIHistoryEntry] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([APIHistoryEntry].self, from: data)) ?? []
    }

    static func append(response: APILabResponse, requestBody: String) {
        var list = load()
        let entry = APIHistoryEntry(id: UUID(),
                                    date: response.date,
                                    method: response.method,
                                    url: response.url,
                                    status: response.status,
                                    elapsedMS: response.elapsedMS,
                                    requestBody: requestBody,
                                    responseBody: String(response.body.prefix(20000)),
                                    contentType: response.contentType)
        list.insert(entry, at: 0)
        if list.count > 50 { list = Array(list.prefix(50)) }
        save(list)
    }

    static func save(_ list: [APIHistoryEntry]) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(list) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
    }
}
