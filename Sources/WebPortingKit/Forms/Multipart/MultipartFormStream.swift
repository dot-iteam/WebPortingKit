#if !hasFeature(Embedded)
import Foundation

/// A parser for multipart bodies held in memory. Malformed or incomplete parts
/// set `isMalformed`; decoders reject the entire form rather than accepting a prefix.
public struct MultipartFormStream {
    public let data: Data
    public let boundary: Data
    public private(set) var isMalformed = false
    private var index = 0
    private var finished = false

    public init?(data: Data, contentType: String) {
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
        self.data = Data(data)
        self.boundary = Data(("\r\n--" + marker).utf8)
        let first = Data(("--" + marker).utf8)
        var search = 0
        var found = false
        while search < self.data.count,
              let range = self.data.range(of: first, in: search..<self.data.count) {
            if (range.lowerBound == 0 || self.data[max(0, range.lowerBound - 2)..<range.lowerBound] == Data("\r\n".utf8)),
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
        guard let separator = data.range(of: Data("\r\n\r\n".utf8), in: headerStart..<data.count),
              let headerText = String(data: data[headerStart..<separator.lowerBound], encoding: .utf8),
              let headers = parseHeaders(headerText) else { return fail() }
        let bodyStart = separator.upperBound
        var search = bodyStart
        while search < data.count,
              let range = data.range(of: boundary, in: search..<data.count) {
            if delimiterEnd(at: range.upperBound) != nil {
                index = range.upperBound
                return MultipartFile(headers: headers, data: data.subdata(in: bodyStart..<range.lowerBound))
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
        if cursor + 2 <= data.count, data[cursor..<cursor + 2] == Data("--".utf8) {
            closing = true
            cursor += 2
        }
        while cursor < data.count, data[cursor] == 0x20 || data[cursor] == 0x09 { cursor += 1 }
        if closing && cursor == data.count { return (cursor, true) }
        guard cursor + 2 <= data.count, data[cursor..<cursor + 2] == Data("\r\n".utf8) else { return nil }
        return (cursor + 2, closing)
    }

    private func parseHeaders(_ text: String) -> [String: String]? {
        var headers: [String: String] = [:]
        for line in text.components(separatedBy: "\r\n") {
            guard let colon = line.firstIndex(of: ":") else { return nil }
            let name = String(line[..<colon]).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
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
#endif
