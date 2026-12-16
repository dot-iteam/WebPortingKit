import Foundation
import Testing
@testable import WebPortingKit

/// Independent test decoder: rejects incomplete output rather than hiding a truncated write.
func decodeTestFrames(_ data: Data) throws -> [HTTP2Frame] {
    let bytes = Array(data)
    var cursor = 0
    var frames: [HTTP2Frame] = []
    while cursor < bytes.count {
        try #require(bytes.count - cursor >= 9)
        let length = Int(bytes[cursor]) << 16 | Int(bytes[cursor + 1]) << 8 | Int(bytes[cursor + 2])
        try #require(bytes.count - cursor - 9 >= length)
        let stream = bytes[(cursor + 5)..<(cursor + 9)].reduce(0) { ($0 << 8) | Int($1) } & 0x7fffffff
        frames.append(.init(type: bytes[cursor + 3], flags: bytes[cursor + 4], stream: stream,
                            payload: Data(bytes[(cursor + 9)..<(cursor + 9 + length)])))
        cursor += 9 + length
    }
    return frames
}
