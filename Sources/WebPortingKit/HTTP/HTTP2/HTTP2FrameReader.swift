#if !hasFeature(Embedded)
import Foundation

actor HTTP2FrameReader {
    let connection: any NativeConnection
    private var input = Data()
    private var eof = false
    init(connection: any NativeConnection) { self.connection = connection }

    func preface() async throws {
        let expected = Data("PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n".utf8)
        guard try await read(expected.count) == expected else { throw HTTP2Failure.protocolError }
    }
    func next() async throws -> HTTP2Frame? {
        guard let head = try await read(9) else { return nil }
        let bytes = Array(head)
        let size = Int(bytes[0]) << 16 | Int(bytes[1]) << 8 | Int(bytes[2])
        guard size <= 16384 else { throw HTTP2Failure.frameSize }
        let stream = Int(bytes[5] & 0x7f) << 24 | Int(bytes[6]) << 16 | Int(bytes[7]) << 8 | Int(bytes[8])
        guard let payload = try await read(size) else { throw HTTP2Failure.protocolError }
        return HTTP2Frame(type: bytes[3], flags: bytes[4], stream: stream, payload: payload)
    }
    private func read(_ size: Int) async throws -> Data? {
        while input.count < size {
            if eof {
                if input.isEmpty { return nil }
                throw HTTP2Failure.protocolError
            }
            let result = try await connection.receive(maximumBytes: 16384)
            guard !result.bytes.isEmpty || result.isEOF else { throw HTTP2Failure.protocolError }
            input.append(result.bytes)
            eof = result.isEOF
        }
        let result = Data(input.prefix(size))
        input.removeFirst(size)
        return result
    }
}
#endif
