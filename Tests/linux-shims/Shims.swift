import Foundation
public enum SHA256 {
    public static func hash(data: Data) -> [UInt8] { return [UInt8](repeating: 0, count: 32) }
}
public enum Insecure {
    public enum SHA1 {
        public static func hash(data: Data) -> [UInt8] { return [UInt8](repeating: 0, count: 20) }
    }
}
extension URL {
    public func startAccessingSecurityScopedResource() -> Bool { return true }
    public func stopAccessingSecurityScopedResource() {}
}
public final class NSFileCoordinator {
    public struct ReadingOptions: OptionSet {
        public let rawValue: UInt
        public init(rawValue: UInt) { self.rawValue = rawValue }
    }
    public init() {}
    public func coordinate(readingItemAt url: URL, options: ReadingOptions = [], error: inout NSError?, byAccessor: (URL) -> Void) {
        byAccessor(url)
        error = nil
    }
}
