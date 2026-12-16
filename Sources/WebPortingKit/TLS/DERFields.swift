#if !hasFeature(Embedded)
import Foundation

/// Minimal bounded DER field reader for unwrapping PKCS#8 and SEC1 keys.
/// Cryptographic parsing and key validation remain the operating system's responsibility.
enum DERFields {
    struct Field {
        let tag: UInt8
        let data: Data
    }
    static func sequence(_ data: Data) throws -> [Field] {
        let bytes = Array(data)
        var cursor = 0
        let root = try read(bytes, cursor: &cursor)
        guard root.tag == 0x30, cursor == bytes.count else { throw HTTPServerError.invalidConfiguration }
        return try contents(root.data)
    }
    static func contents(_ data: Data) throws -> [Field] {
        let content = Array(data)
        var cursor = 0
        var fields: [Field] = []
        while cursor < content.count { fields.append(try read(content, cursor: &cursor)) }
        return fields
    }
    private static func read(_ bytes: [UInt8], cursor: inout Int) throws -> Field {
        guard bytes.count - cursor >= 2 else { throw HTTPServerError.invalidConfiguration }
        let tag = bytes[cursor]
        let first = bytes[cursor + 1]
        cursor += 2
        var length = Int(first)
        if first & 0x80 != 0 {
            let count = Int(first & 0x7f)
            guard (1...4).contains(count), bytes.count - cursor >= count, bytes[cursor] != 0 else {
                throw HTTPServerError.invalidConfiguration
            }
            length = 0
            for _ in 0..<count { length = length * 256 + Int(bytes[cursor]); cursor += 1 }
            guard length >= 128 else { throw HTTPServerError.invalidConfiguration }
        }
        guard length <= bytes.count - cursor else { throw HTTPServerError.invalidConfiguration }
        defer { cursor += length }
        return Field(tag: tag, data: Data(bytes[cursor..<(cursor + length)]))
    }
}
#endif
