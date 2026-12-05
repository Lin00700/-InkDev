import Foundation
public struct compression_stream {
    public var dst_ptr: UnsafeMutablePointer<UInt8>?
    public var dst_size: Int
    public var src_ptr: UnsafePointer<UInt8>?
    public var src_size: Int
    public var state: UnsafeMutableRawPointer?
    public init(dst_ptr: UnsafeMutablePointer<UInt8>?, dst_size: Int, src_ptr: UnsafePointer<UInt8>?, src_size: Int, state: UnsafeMutableRawPointer?) {
        self.dst_ptr = dst_ptr; self.dst_size = dst_size; self.src_ptr = src_ptr; self.src_size = src_size; self.state = state
    }
}
public let COMPRESSION_STATUS_OK: Int32 = 0
public let COMPRESSION_STATUS_END: Int32 = 1
public let COMPRESSION_STATUS_ERROR: Int32 = -1
public let COMPRESSION_ZLIB: Int32 = 1
public let COMPRESSION_STREAM_DECODE: Int32 = 0
public struct CompressionFlags { public var rawValue: UInt32; public init(rawValue: UInt32) { self.rawValue = rawValue } }
public let COMPRESSION_STREAM_FINALIZE = CompressionFlags(rawValue: 1)
public func compression_stream_init(_ stream: UnsafeMutablePointer<compression_stream>, _ operation: Int32, _ algorithm: Int32) -> Int32 { return 0 }
public func compression_stream_process(_ stream: UnsafeMutablePointer<compression_stream>, _ flags: Int32) -> Int32 { return 0 }
public func compression_stream_destroy(_ stream: UnsafeMutablePointer<compression_stream>) {}
public let COMPRESSION_LZMA: Int32 = 6
public let COMPRESSION_LZ4: Int32 = 5
