#if !hasFeature(Embedded)
import Foundation

/// Strict parameter parsing prevents conflicting duplicate parameters and accepts
/// quoted semicolons and escaped quotes without splitting the value.
func parseMIMEParameters(_ value: String) -> (type: String, parameters: [String: String])? {
    let bytes = Array(value.utf8)
    var cursor = 0
    func skipWhitespace() {
        while cursor < bytes.count, bytes[cursor] == 32 || bytes[cursor] == 9 { cursor += 1 }
    }
    skipWhitespace()
    let start = cursor
    while cursor < bytes.count, bytes[cursor] != 59 { cursor += 1 }
    let type = String(decoding: bytes[start..<cursor], as: UTF8.self)
        .trimmingCharacters(in: .whitespaces).lowercased()
    var parameters: [String: String] = [:]
    while cursor < bytes.count {
        cursor += 1
        skipWhitespace()
        let nameStart = cursor
        while cursor < bytes.count, isHTTPTokenByte(bytes[cursor]) { cursor += 1 }
        guard cursor > nameStart else { return nil }
        let name = String(decoding: bytes[nameStart..<cursor], as: UTF8.self).lowercased()
        skipWhitespace()
        guard cursor < bytes.count, bytes[cursor] == 61 else { return nil }
        cursor += 1
        skipWhitespace()
        var parameter: [UInt8] = []
        if cursor < bytes.count, bytes[cursor] == 34 {
            cursor += 1
            var closed = false
            while cursor < bytes.count {
                var byte = bytes[cursor]
                cursor += 1
                if byte == 34 { closed = true; break }
                if byte == 92 {
                    guard cursor < bytes.count else { return nil }
                    byte = bytes[cursor]
                    cursor += 1
                }
                guard byte == 9 || (byte >= 32 && byte != 127) else { return nil }
                parameter.append(byte)
            }
            guard closed else { return nil }
        } else {
            while cursor < bytes.count, isHTTPTokenByte(bytes[cursor]) {
                parameter.append(bytes[cursor])
                cursor += 1
            }
            guard !parameter.isEmpty else { return nil }
        }
        skipWhitespace()
        guard cursor == bytes.count || bytes[cursor] == 59,
              parameters[name] == nil,
              let decoded = String(bytes: parameter, encoding: .utf8) else { return nil }
        parameters[name] = decoded
    }
    return (type, parameters)
}
#endif
