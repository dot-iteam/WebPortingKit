#if !hasFeature(Embedded)
import Foundation
#endif

/// Buffered bytes with value semantics. Storage can be shared until mutation.
public struct HTTPBody: Sendable, Equatable {
    #if hasFeature(Embedded)
    typealias Storage = [UInt8]
    #else
    typealias Storage = Data
    public var data: Data { storage }
    public init(data: Data) { self.storage = data }
    #endif

    private(set) var storage: Storage
    init(storage: Storage) { self.storage = storage }
    public init() { storage = Storage() }
    public init(string: String) { storage = Storage(string.utf8) }
    public init<Bytes: Sequence>(bytes: Bytes) where Bytes.Element == UInt8 { storage = Storage(bytes) }
    /// Returns a byte array with zero-based indices.
    public var bytes: [UInt8] { Array(storage) }
    public var count: Int { storage.count }
    public var isEmpty: Bool { storage.isEmpty }
    public var readableBytes: Int { storage.count }
    public var readerIndex: Int { 0 }
    public func withUnsafeBytes<Result>(_ body: (UnsafeRawBufferPointer) throws -> Result) rethrows -> Result {
        try storage.withUnsafeBytes(body)
    }
    public mutating func append(_ other: HTTPBody) { storage.append(contentsOf: other.storage) }
    public func getBytes(at index: Int, length: Int) -> [UInt8]? {
        guard validRange(index, length) else { return nil }
        return withUnsafeBytes { raw in Array(raw[index..<(index + length)]) }
    }
    /// Returns nil for invalid ranges or malformed UTF-8.
    public func getString(at index: Int, length: Int) -> String? {
        guard validRange(index, length) else { return nil }
        return withUnsafeBytes { raw in
            let bytes = raw[index..<(index + length)]
            #if hasFeature(Embedded)
            // Match Foundation's UTF-8 decoding when the buffer begins with a BOM.
            return String(validating: bytes.starts(with: [0xef, 0xbb, 0xbf]) ? bytes.dropFirst(3) : bytes, as: UTF8.self)
            #else
            return String(bytes: bytes, encoding: .utf8)
            #endif
        }
    }
    private func validRange(_ index: Int, _ length: Int) -> Bool {
        index >= 0 && length >= 0 && index <= storage.count && length <= storage.count - index
    }
}
