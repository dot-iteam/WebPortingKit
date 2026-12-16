#if !hasFeature(Embedded)
import Foundation

enum HPACKError: Error { case invalidEncoding, headerLimit }

struct HPACKDecoder {
    private var dynamic: [(String, String)] = []
    private var tableBytes = 0
    private var tableLimit = 4096
    let maximumHeaderBytes: Int
    let maximumHeaderCount: Int

    mutating func decode(_ data: Data) throws -> HTTPHeaders {
        let bytes = Array(data)
        var cursor = 0
        var headers = HTTPHeaders()
        var size = 0
        var sawField = false
        while cursor < bytes.count {
            let byte = bytes[cursor]
            if byte & 0xe0 == 0x20 {
                guard !sawField else { throw HPACKError.invalidEncoding }
                let count = try integer(bytes, cursor: &cursor, prefix: 5)
                guard count <= 4096 else { throw HPACKError.invalidEncoding }
                tableLimit = count
                evict()
                continue
            }
            sawField = true
            let field: (String, String)
            if byte & 0x80 != 0 {
                field = try indexed(integer(bytes, cursor: &cursor, prefix: 7))
            } else {
                let indexedLiteral = byte & 0x40 != 0
                let index = try integer(bytes, cursor: &cursor, prefix: indexedLiteral ? 6 : 4)
                let name = try index == 0 ? string(bytes, cursor: &cursor) : indexed(index).0
                let value = try string(bytes, cursor: &cursor)
                field = (name, value)
                if indexedLiteral {
                    let count = name.utf8.count + value.utf8.count + 32
                    if count > tableLimit { dynamic.removeAll(); tableBytes = 0 }
                    else {
                        dynamic.insert(field, at: 0)
                        tableBytes += count
                        evict()
                    }
                }
            }
            let fieldBytes = field.0.utf8.count + field.1.utf8.count + 32
            guard fieldBytes <= maximumHeaderBytes - size, headers.count < maximumHeaderCount else {
                throw HPACKError.headerLimit
            }
            size += fieldBytes
            headers.add(name: field.0, value: field.1)
        }
        return headers
    }

    private mutating func evict() {
        while tableBytes > tableLimit, let field = dynamic.popLast() {
            tableBytes -= field.0.utf8.count + field.1.utf8.count + 32
        }
    }
    private func indexed(_ index: Int) throws -> (String, String) {
        guard index > 0 else { throw HPACKError.invalidEncoding }
        if index <= HPACKTables.fields.count { return HPACKTables.fields[index - 1] }
        let offset = index - HPACKTables.fields.count - 1
        guard offset < dynamic.count else { throw HPACKError.invalidEncoding }
        return dynamic[offset]
    }
    private func integer(_ bytes: [UInt8], cursor: inout Int, prefix: Int) throws -> Int {
        guard cursor < bytes.count else { throw HPACKError.invalidEncoding }
        let mask = (1 << prefix) - 1
        var value = Int(bytes[cursor]) & mask
        cursor += 1
        if value < mask { return value }
        var shift = 0
        while cursor < bytes.count {
            let byte = bytes[cursor]
            cursor += 1
            guard shift < 56 else { throw HPACKError.invalidEncoding }
            value += Int(byte & 0x7f) << shift
            if byte & 0x80 == 0 { return value }
            shift += 7
        }
        throw HPACKError.invalidEncoding
    }
    private func string(_ bytes: [UInt8], cursor: inout Int) throws -> String {
        guard cursor < bytes.count else { throw HPACKError.invalidEncoding }
        let huffman = bytes[cursor] & 0x80 != 0
        let count = try integer(bytes, cursor: &cursor, prefix: 7)
        guard count <= bytes.count - cursor else { throw HPACKError.invalidEncoding }
        let slice = bytes[cursor..<(cursor + count)]
        cursor += count
        let decoded = try huffman ? HPACKHuffman.decode(slice, limit: maximumHeaderBytes) : Array(slice)
        guard decoded.count <= maximumHeaderBytes, let text = String(bytes: decoded, encoding: .utf8) else {
            throw HPACKError.invalidEncoding
        }
        return text
    }
}
#endif
