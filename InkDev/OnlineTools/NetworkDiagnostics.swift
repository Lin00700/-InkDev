import Foundation
import Network
import Security
import Darwin

// MARK: - DNS 模型

enum DNSQueryType: String, CaseIterable, Identifiable {
    case a = "A"
    case aaaa = "AAAA"
    case cname = "CNAME"
    case txt = "TXT"
    case mx = "MX"
    case ns = "NS"

    var id: String { rawValue }

    var code: UInt16 {
        switch self {
        case .a: return 1
        case .ns: return 2
        case .cname: return 5
        case .mx: return 15
        case .txt: return 16
        case .aaaa: return 28
        }
    }
}

struct DNSAnswer: Identifiable {
    let id = UUID()
    let name: String
    let type: String
    let ttl: Int
    let value: String
}

struct DNSResult {
    let queryName: String
    let queryType: DNSQueryType
    let server: String
    let answers: [DNSAnswer]
    let elapsedMS: Double
    let error: String?
}

struct HostResolution {
    let host: String
    let v4: [String]
    let v6: [String]
    let elapsedMS: Double
    let error: String?
}

struct HTTPProbeResult {
    let url: String
    let status: Int
    let elapsedMS: Double
    let headers: [(String, String)]
    let bodyPreview: String
    let contentType: String
    let tlsChain: [X509Summary]
    let error: String?
}

struct TCPProbeResult {
    let host: String
    let port: UInt16
    let attempts: Int
    let latencies: [Double]
    let error: String?

    var successCount: Int { latencies.count }
    var loss: Double {
        guard attempts > 0 else { return 0 }
        return Double(attempts - latencies.count) / Double(attempts)
    }
    var minimum: Double { latencies.min() ?? 0 }
    var maximum: Double { latencies.max() ?? 0 }
    var average: Double {
        guard !latencies.isEmpty else { return 0 }
        return latencies.reduce(0, +) / Double(latencies.count)
    }
}

// MARK: - DNS 客户端（手写 DNS 报文，只在你点查询时发一次 UDP）

enum DNSClient {

    static func query(name: String, type: DNSQueryType, server: String = "1.1.1.1", timeout: TimeInterval = 5) -> DNSResult {
        let started = Date()
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return DNSResult(queryName: name, queryType: type, server: server, answers: [],
                             elapsedMS: 0, error: "域名为空。")
        }
        guard let packet = makeQuery(name: trimmed, type: type) else {
            return DNSResult(queryName: trimmed, queryType: type, server: server, answers: [],
                             elapsedMS: 0, error: "域名格式不合法。")
        }

        let fd = socket(AF_INET, SOCK_DGRAM, 0)
        guard fd >= 0 else {
            return DNSResult(queryName: trimmed, queryType: type, server: server, answers: [],
                             elapsedMS: 0, error: "创建 UDP 套接字失败。")
        }
        defer { close(fd) }

        var tv = timeval(tv_sec: Int(timeout), tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = UInt16(53).bigEndian
        guard inet_pton(AF_INET, server, &address.sin_addr) == 1 else {
            return DNSResult(queryName: trimmed, queryType: type, server: server, answers: [],
                             elapsedMS: Date().timeIntervalSince(started) * 1000, error: "DNS 服务器地址不合法：\(server)")
        }

        let sent = packet.withUnsafeBytes { buffer -> Int in
            return withUnsafePointer(to: &address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                    sendto(fd, buffer.baseAddress, packet.count, 0, sockaddrPointer,
                           socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
        guard sent == packet.count else {
            return DNSResult(queryName: trimmed, queryType: type, server: server, answers: [],
                             elapsedMS: Date().timeIntervalSince(started) * 1000, error: "发送 DNS 查询失败。")
        }

        var buffer = [UInt8](repeating: 0, count: 2048)
        let received = recv(fd, &buffer, buffer.count, 0)
        let elapsed = Date().timeIntervalSince(started) * 1000
        guard received > 0 else {
            return DNSResult(queryName: trimmed, queryType: type, server: server, answers: [],
                             elapsedMS: elapsed, error: "没有收到响应（超时或被网络拦截）。")
        }
        let data = Data(buffer.prefix(Int(received)))
        let parsed = parseResponse(data: data, queryName: trimmed, type: type)
        return DNSResult(queryName: trimmed, queryType: type, server: server,
                         answers: parsed.answers, elapsedMS: elapsed, error: parsed.error)
    }

    // MARK: 查询报文

    private static func makeQuery(name: String, type: DNSQueryType) -> Data? {
        var data = Data()
        let identifier = UInt16.random(in: 0...65535)
        data.append(UInt8(identifier >> 8))
        data.append(UInt8(identifier & 0xFF))
        data.append(contentsOf: [0x01, 0x00])   // 标准查询，期望递归
        data.append(contentsOf: [0x00, 0x01])   // QDCOUNT
        data.append(contentsOf: [0x00, 0x00])
        data.append(contentsOf: [0x00, 0x00])
        data.append(contentsOf: [0x00, 0x00])

        let labels = name.split(separator: ".").map(String.init)
        guard !labels.isEmpty else { return nil }
        for label in labels {
            guard label.count > 0, label.count <= 63,
                  let labelData = label.data(using: .utf8) else { return nil }
            data.append(UInt8(labelData.count))
            data.append(labelData)
        }
        data.append(0)
        data.append(UInt8(type.code >> 8))
        data.append(UInt8(type.code & 0xFF))
        data.append(contentsOf: [0x00, 0x01])   // IN
        return data
    }

    // MARK: 响应解析

    private static func parseResponse(data: Data, queryName: String, type: DNSQueryType) -> (answers: [DNSAnswer], error: String?) {
        let bytes = [UInt8](data)
        guard bytes.count >= 12 else { return ([], "响应太短。") }
        let flags = UInt16(bytes[2]) << 8 | UInt16(bytes[3])
        let rcode = flags & 0x0F
        if rcode != 0 {
            let message: String
            switch rcode {
            case 1: message = "格式错误（FORMERR）"
            case 2: message = "服务器故障（SERVFAIL）"
            case 3: message = "域名不存在（NXDOMAIN）"
            case 4: message = "查询类型不支持（NOTIMP）"
            case 5: message = "服务器拒绝（REFUSED）"
            default: message = "错误码 \(rcode)"
            }
            return ([], message)
        }
        let questionCount = Int(UInt16(bytes[4]) << 8 | UInt16(bytes[5]))
        let answerCount = Int(UInt16(bytes[6]) << 8 | UInt16(bytes[7]))
        var offset = 12

        // 跳过问题段
        for _ in 0..<questionCount {
            guard skipName(bytes: bytes,offset: &offset) else { return ([], "问题段损坏。") }
            offset += 4
            guard offset <= bytes.count else { return ([], "问题段越界。") }
        }

        var answers: [DNSAnswer] = []
        for _ in 0..<answerCount {
            guard let name = readName(bytes: bytes, offset: &offset) else { break }
            guard offset + 10 <= bytes.count else { break }
            let recordType = UInt16(bytes[offset]) << 8 | UInt16(bytes[offset + 1])
            let ttl = Int(bytes[offset + 4]) << 24 | Int(bytes[offset + 5]) << 16 | Int(bytes[offset + 6]) << 8 | Int(bytes[offset + 7])
            let length = Int(UInt16(bytes[offset + 8]) << 8 | UInt16(bytes[offset + 9]))
            offset += 10
            guard length >= 0, offset + length <= bytes.count else { break }
            let value: String
            switch recordType {
            case 1 where length == 4:
                value = "\(bytes[offset]).\(bytes[offset + 1]).\(bytes[offset + 2]).\(bytes[offset + 3])"
            case 28 where length == 16:
                var addr = in6_addr()
                withUnsafeMutableBytes(of: &addr) { destination in
                    for index in 0..<16 { destination[index] = bytes[offset + index] }
                }
                var text = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
                inet_ntop(AF_INET6, &addr, &text, socklen_t(INET6_ADDRSTRLEN))
                value = String(cString: text)
            case 5, 2, 12:
                var cursor = offset
                value = readName(bytes: bytes, offset: &cursor) ?? "（无法解析）"
            case 15 where length >= 3:
                let preference = Int(UInt16(bytes[offset]) << 8 | UInt16(bytes[offset + 1]))
                var cursor = offset + 2
                let exchange = readName(bytes: bytes, offset: &cursor) ?? "?"
                value = "\(preference) \(exchange)"
            case 16:
                var cursor = offset
                var texts: [String] = []
                let end = offset + length
                while cursor < end {
                    let textLength = Int(bytes[cursor])
                    cursor += 1
                    guard cursor + textLength <= end else { break }
                    texts.append(String(bytes: bytes[cursor..<(cursor + textLength)], encoding: .utf8) ?? "")
                    cursor += textLength
                }
                value = texts.joined(separator: " ")
            default:
                value = "<\(length) 字节>"
            }
            answers.append(DNSAnswer(name: name,
                                     type: typeName(recordType),
                                     ttl: ttl,
                                     value: value))
            offset += length
        }
        return (answers, nil)
    }

    private static func skipName(bytes: [UInt8], offset: inout Int) -> Bool {
        var safety = 0
        while offset < bytes.count {
            let length = Int(bytes[offset])
            if length == 0 { offset += 1; return true }
            if length & 0xC0 == 0xC0 { offset += 2; return true }
            offset += 1 + length
            safety += 1
            if safety > 128 { return false }
        }
        return false
    }

    private static func readName(bytes: [UInt8], offset: inout Int) -> String? {
        var labels: [String] = []
        var cursor = offset
        var jumped = false
        var safety = 0
        while cursor < bytes.count {
            let length = Int(bytes[cursor])
            if length == 0 {
                if !jumped { offset = cursor + 1 }
                return labels.joined(separator: ".")
            }
            if length & 0xC0 == 0xC0 {
                guard cursor + 1 < bytes.count else { return labels.joined(separator: ".") }
                let pointer = Int(UInt16(bytes[cursor] & 0x3F) << 8 | UInt16(bytes[cursor + 1]))
                if !jumped { offset = cursor + 2 }
                jumped = true
                cursor = pointer
                safety += 1
                if safety > 64 { return labels.joined(separator: ".") }
                continue
            }
            cursor += 1
            guard cursor + length <= bytes.count else { return labels.joined(separator: ".") }
            let label = String(bytes: bytes[cursor..<(cursor + length)], encoding: .utf8) ?? "?"
            labels.append(label)
            cursor += length
            safety += 1
            if safety > 128 { return labels.joined(separator: ".") }
        }
        return labels.isEmpty ? nil : labels.joined(separator: ".")
    }

    private static func typeName(_ code: UInt16) -> String {
        switch code {
        case 1: return "A"
        case 2: return "NS"
        case 5: return "CNAME"
        case 6: return "SOA"
        case 12: return "PTR"
        case 15: return "MX"
        case 16: return "TXT"
        case 28: return "AAAA"
        default: return "TYPE\(code)"
        }
    }
}

// MARK: - 主机解析 / 延迟 / HTTP / TLS

enum NetworkDiagnostics {

    // MARK: getaddrinfo

    static func resolve(host: String) -> HostResolution {
        let started = Date()
        var hints = addrinfo(ai_flags: 0,
                             ai_family: AF_UNSPEC,
                             ai_socktype: SOCK_STREAM,
                             ai_protocol: 0,
                             ai_addrlen: 0,
                             ai_canonname: nil,
                             ai_addr: nil,
                             ai_next: nil)
        var result: UnsafeMutablePointer<addrinfo>?
        let status = getaddrinfo(host, nil, &hints, &result)
        guard status == 0, let first = result else {
            let message = String(cString: gai_strerror(status))
            return HostResolution(host: host, v4: [], v6: [], elapsedMS: Date().timeIntervalSince(started) * 1000, error: message)
        }
        defer { freeaddrinfo(first) }

        var v4: [String] = []
        var v6: [String] = []
        var pointer: UnsafeMutablePointer<addrinfo>? = first
        while let current = pointer {
            if let address = current.pointee.ai_addr {
                
                if current.pointee.ai_family == AF_INET {
                    var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                    address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { sock in
                        var addr = sock.pointee.sin_addr
                        inet_ntop(AF_INET, &addr, &buffer, socklen_t(INET_ADDRSTRLEN))
                    }
                    let text = String(cString: buffer)
                    if !text.isEmpty && !v4.contains(text) { v4.append(text) }
                } else if current.pointee.ai_family == AF_INET6 {
                    var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
                    address.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { sock in
                        var addr = sock.pointee.sin6_addr
                        inet_ntop(AF_INET6, &addr, &buffer, socklen_t(INET6_ADDRSTRLEN))
                    }
                    let text = String(cString: buffer)
                    if !text.isEmpty && !v6.contains(text) { v6.append(text) }
                }
            }
            pointer = current.pointee.ai_next
        }
        return HostResolution(host: host, v4: v4, v6: v6,
                              elapsedMS: Date().timeIntervalSince(started) * 1000, error: nil)
    }

    static func reverseLookup(ip: String) -> String? {
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        guard inet_pton(AF_INET, ip, &address.sin_addr) == 1 else { return nil }
        var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        let status = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sock in
                getnameinfo(sock, socklen_t(MemoryLayout<sockaddr_in>.size),
                            &host, socklen_t(NI_MAXHOST), nil, 0, NI_NAMEREQD)
            }
        }
        guard status == 0 else { return nil }
        return String(cString: host)
    }

    // MARK: TCP 延迟 / 丢包

    static func tcpProbe(host: String, port: UInt16, attempts: Int = 5, timeout: TimeInterval = 3,
                         completion: @escaping (TCPProbeResult) -> Void) {
        let total = max(1, min(attempts, 20))
        var latencies: [Double] = []
        func attempt(_ index: Int) {
            if index >= total {
                completion(TCPProbeResult(host: host, port: port, attempts: total, latencies: latencies, error: nil))
                return
            }
            tcpConnect(host: host, port: port, timeout: timeout) { ms in
                if let ms = ms { latencies.append(ms) }
                attempt(index + 1)
            }
        }
        attempt(0)
    }

    static func tcpConnect(host: String, port: UInt16, timeout: TimeInterval,
                           completion: @escaping (Double?) -> Void) {
        let started = Date()
        let endpointPort = NWEndpoint.Port(rawValue: port) ?? NWEndpoint.Port(rawValue: 443)!
        let connection = NWConnection(host: NWEndpoint.Host(host),
                                      port: endpointPort,
                                      using: .tcp)
        var finished = false
        let lock = NSLock()
        func finish(_ value: Double?) {
            lock.lock()
            if finished { lock.unlock(); return }
            finished = true
            lock.unlock()
            connection.cancel()
            DispatchQueue.main.async { completion(value) }
        }
        connection.stateUpdateHandler = { state in
            switch state {
            case .ready:
                finish(Date().timeIntervalSince(started) * 1000)
            case .failed, .cancelled:
                finish(nil)
            default:
                break
            }
        }
        connection.start(queue: DispatchQueue.global(qos: .utility))
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
            finish(nil)
        }
    }

    // MARK: HTTP / TLS

    static func httpProbe(urlString: String, method: String = "GET", timeout: TimeInterval = 15,
                          completion: @escaping (HTTPProbeResult) -> Void) {
        guard let url = URL(string: urlString) else {
            completion(HTTPProbeResult(url: urlString, status: 0, elapsedMS: 0, headers: [],
                                       bodyPreview: "", contentType: "", tlsChain: [],
                                       error: "URL 不合法。"))
            return
        }
        let capture = TLSCapture()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        let session = URLSession(configuration: configuration, delegate: capture, delegateQueue: nil)
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = timeout
        let started = Date()

        session.dataTask(with: request) { data, response, error in
            let elapsed = Date().timeIntervalSince(started) * 1000
            DispatchQueue.main.async {
                session.finishTasksAndInvalidate()
                if let error = error {
                    completion(HTTPProbeResult(url: urlString, status: 0, elapsedMS: elapsed,
                                               headers: [], bodyPreview: "", contentType: "",
                                               tlsChain: capture.chain,
                                               error: error.localizedDescription))
                    return
                }
                let http = response as? HTTPURLResponse
                var headers: [(String, String)] = []
                if let all = http?.allHeaderFields {
                    for (key, value) in all {
                        headers.append((String(describing: key), String(describing: value)))
                    }
                    headers.sort { $0.0 < $1.0 }
                }
                let bodyText = data.flatMap { String(data: $0.prefix(4000), encoding: .utf8) } ?? ""
                completion(HTTPProbeResult(url: urlString,
                                           status: http?.statusCode ?? 0,
                                           elapsedMS: elapsed,
                                           headers: headers,
                                           bodyPreview: bodyText,
                                           contentType: http?.value(forHTTPHeaderField: "Content-Type") ?? "",
                                           tlsChain: capture.chain,
                                           error: nil))
            }
        }.resume()
    }
}

// MARK: - 抓取 TLS 证书链

final class TLSCapture: NSObject, URLSessionDelegate {
    private(set) var chain: [X509Summary] = []

    func urlSession(_ session: URLSession,
                    didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        var certificates: [SecCertificate] = []
        if let copy = SecTrustCopyCertificateChain(trust) as? [SecCertificate] {
            certificates = copy
        } else {
            let count = SecTrustGetCertificateCount(trust)
            for index in 0..<count {
                if let certificate = SecTrustGetCertificateAtIndex(trust, index) {
                    certificates.append(certificate)
                }
            }
        }
        chain = certificates.map { certificate in
            let der = SecCertificateCopyData(certificate) as Data
            return X509Parser.summary(der: der)
        }
        completionHandler(.performDefaultHandling, nil)
    }
}
