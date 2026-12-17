#if !hasFeature(Embedded)
import Foundation
#endif

/// A parser for multipart bodies held in memory. Malformed or incomplete parts
/// set `isMalformed`; decoders reject the entire form rather than accepting a prefix.
public struct MultipartFormStream {
    public let body: HTTPBody
    public let boundaryBytes: [UInt8]
    #if !hasFeature(Embedded)
    public var data: Data { body.data }
    public var boundary: Data { Data(boundaryBytes) }
    #endif
    public private(set) var isMalformed = false
    private var index = 0
    private var finished = false

    #if !hasFeature(Embedded)
    public init?(data: Data, contentType: String) {
        self.init(body: HTTPBody(data: Data(data)), contentType: contentType)
    }
    #endif

    /// The buffered input as a byte array.
    public var bytes: [UInt8] { body.bytes }

    /// Creates a parser for a buffered byte array.
    public init?(bytes: [UInt8], contentType: String) {
        self.init(body: HTTPBody(bytes: bytes), contentType: contentType)
    }

    public init?(body: HTTPBody, contentType: String) {
        guard let parsed = parseMIMEParameters(contentType),
              parsed.type == "multipart/form-data",
              let marker = parsed.parameters["boundary"],
              (1...70).contains(marker.utf8.count),
              marker.last != " ",
              marker.utf8.allSatisfy({ byte in
                  byte == 0x20 || (0x30...0x39).contains(byte)
                      || (0x41...0x5A).contains(byte) || (0x61...0x7A).contains(byte)
                      || Array("'()+_,-./:=?".utf8).contains(byte)
              }) else { return nil }
        self.body = body
        let first = Array(("--" + marker).utf8)
        self.boundaryBytes = [13, 10] + first
        var search = 0
        var found = false
        while search < body.count,
              let range = find(first, from: search) {
            if (range.lowerBound == 0 || matches([13, 10], at: range.lowerBound - 2)),
               delimiterEnd(at: range.upperBound) != nil {
                index = range.upperBound
                found = true
                break
            }
            search = range.lowerBound + 1
        }
        guard found else { return nil }
    }

    /// Returns nil at the closing delimiter or on malformed input.
    public mutating func next() -> MultipartFile? {
        guard !finished, !isMalformed else { return nil }
        guard let delimiter = delimiterEnd(at: index) else { return fail() }
        if delimiter.closing {
            finished = true
            return nil
        }
        let headerStart = delimiter.end
        guard let separator = find([13, 10, 13, 10], from: headerStart),
              let headerText = body.getString(at: headerStart, length: separator.lowerBound - headerStart),
              let headers = parseHeaders(headerText) else { return fail() }
        let bodyStart = separator.upperBound
        var search = bodyStart
        while search < body.count,
              let range = find(boundaryBytes, from: search) {
            if delimiterEnd(at: range.upperBound) != nil {
                index = range.upperBound
                let start = body.storage.startIndex + bodyStart
                let end = body.storage.startIndex + range.lowerBound
                return MultipartFile(headers: headers, body: HTTPBody(storage: HTTPBody.Storage(body.storage[start..<end])))
            }
            search = range.lowerBound + 1
        }
        return fail()
    }

    private mutating func fail() -> MultipartFile? {
        isMalformed = true
        return nil
    }

    // A boundary is a complete delimiter line, not merely a byte prefix in a file.
    private func delimiterEnd(at offset: Int) -> (end: Int, closing: Bool)? {
        var cursor = offset
        var closing = false
        if matches([45, 45], at: cursor) {
            closing = true
            cursor += 2
        }
        while cursor < body.count, byte(at: cursor) == 32 || byte(at: cursor) == 9 { cursor += 1 }
        if closing && cursor == body.count { return (cursor, true) }
        guard matches([13, 10], at: cursor) else { return nil }
        return (cursor + 2, closing)
    }

    private func byte(at offset: Int) -> UInt8 {
        body.storage[body.storage.startIndex + offset]
    }

    private func matches(_ pattern: [UInt8], at offset: Int) -> Bool {
        guard offset >= 0, offset <= body.count - pattern.count else { return false }
        return pattern.indices.allSatisfy { byte(at: offset + $0) == pattern[$0] }
    }

    private func find(_ pattern: [UInt8], from offset: Int) -> Range<Int>? {
        let last = body.count - pattern.count
        guard offset <= last else { return nil }
        return body.withUnsafeBytes { bytes in
            for position in offset...last where bytes[position] == pattern[0] {
                if bytes[position..<(position + pattern.count)].elementsEqual(pattern) {
                    return position..<(position + pattern.count)
                }
            }
            return nil
        }
    }

    private func parseHeaders(_ text: String) -> [String: String]? {
        var headers: [String: String] = [:]
        for line in text.split(separator: "\r\n", omittingEmptySubsequences: false) {
            guard let colon = line.firstIndex(of: ":") else { return nil }
            let name = String(line[..<colon]).lowercased()
            let value = trimHTTPWhitespace(line[line.index(after: colon)...])
            guard !name.isEmpty, name.utf8.allSatisfy(isHTTPTokenByte),
                  headers[name] == nil,
                  value.utf8.allSatisfy({ $0 == 9 || ($0 >= 32 && $0 != 127) }) else { return nil }
            headers[name] = value
        }
        guard let disposition = headers["content-disposition"],
              let parsed = parseMIMEParameters(disposition),
              parsed.type == "form-data", parsed.parameters["name"] != nil else { return nil }
        return headers
    }
}
