#if !hasFeature(Embedded)
import Foundation

struct HTTP2Frame: Sendable {
    let type: UInt8
    let flags: UInt8
    let stream: Int
    let payload: Data

    var bytes: Data {
        let count = payload.count
        var data = Data([UInt8((count >> 16) & 255), UInt8((count >> 8) & 255), UInt8(count & 255), type, flags])
        data.append(contentsOf: Self.integer(stream))
        data.append(payload)
        return data
    }
    static func integer(_ value: Int) -> [UInt8] {
        [UInt8((value >> 24) & 255), UInt8((value >> 16) & 255), UInt8((value >> 8) & 255), UInt8(value & 255)]
    }
    static func integer(_ data: Data) -> Int { data.prefix(4).reduce(0) { ($0 << 8) | Int($1) } }
}

enum HTTP2Failure: Error {
    case protocolError, frameSize, flowControl, compression, closed, streamClosed, excessiveLoad
    var code: Int {
        switch self {
        case .protocolError: 1
        case .frameSize: 6
        case .flowControl: 3
        case .compression: 9
        case .closed: 2
        case .streamClosed: 5
        case .excessiveLoad: 11
        }
    }
}
#endif
