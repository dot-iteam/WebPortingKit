/// Incremental final-response encoder shared by native transports.
/// The caller awaits each transport write before requesting the next body chunk.
struct HTTP1ResponseEncoder: Sendable {
    typealias Bytes = HTTPBody.Storage

    enum BodyLength: Sendable, Equatable {
        case known(Int)
        case streaming
    }

    /// Select framing after preparing an application response. For HEAD and
    /// 304, the length describes the selected representation, not the wire body.
    static func bodyLength(for response: HTTPResponse, method: HTTPMethod) -> BodyLength {
        if method == .HEAD || response.status == .notModified {
            if let value = response.headers.first(name: "content-length"), let count = Int(value), count >= 0 {
                return .known(count)
            }
            return .streaming
        }
        #if !hasFeature(Embedded)
        if response.bodyStream != nil { return .streaming }
        #endif
        if response.trailers?.isEmpty == false { return .streaming }
        return .known(response.body?.count ?? 0)
    }

    enum Framing: Sendable, Equatable {
        case suppressed
        case contentLength(Int)
        case chunked
        case closeDelimited
    }

    struct Head: Sendable {
        let bytes: Bytes
        let framing: Framing
        let closesConnection: Bool
    }

    enum Failure: Error, Equatable {
        case invalidLimits, invalidState, unsupportedVersion, unsupportedStatus
        case invalidLength, invalidField, headersTooLarge, chunkTooLarge
        case bodyLengthMismatch, bodyForbidden, trailersForbidden
    }

    private enum State: Sendable {
        case idle, body(Framing), finished, failed
    }

    private let maximumHeadBytes: Int
    private let maximumChunkBytes: Int
    private var state: State = .idle
    private var remainingBytes: Int = 0

    init(maximumHeadBytes: Int = 32 * 1024, maximumChunkBytes: Int = 64 * 1024) throws(Failure) {
        guard maximumHeadBytes > 0, maximumChunkBytes > 0 else { throw Failure.invalidLimits }
        self.maximumHeadBytes = maximumHeadBytes
        self.maximumChunkBytes = maximumChunkBytes
    }

    /// One encoder represents one final response. Informational responses and protocol
    /// switches need separate transport handling and are deliberately rejected here.
    mutating func encodeHead(version: HTTPVersion, requestMethod: HTTPMethod,
                             status: HTTPResponseStatus, headers: HTTPHeaders,
                             bodyLength: BodyLength, closeConnection: Bool = false) throws(Failure) -> Head {
        do throws(Failure) {
            guard case .idle = state else { throw Failure.invalidState }
            guard version == .http1_0 || version == .http1_1 else { throw Failure.unsupportedVersion }
            guard (200...599).contains(status.code),
                  !(requestMethod == .CONNECT && status.code < 300) else { throw Failure.unsupportedStatus }
            if case .known(let count) = bodyLength, count < 0 { throw Failure.invalidLength }
            var fields = headers
            fields.remove(name: "content-length")
            fields.remove(name: "transfer-encoding")
            fields.remove(name: "trailer")
            let framing: Framing
            if status.code == 204 || status.code == 304 || status.code == 205 || requestMethod == .HEAD {
                framing = .suppressed
                if status.code == 205 {
                    fields.add(name: "Content-Length", value: "0")
                } else if status.code != 204, case .known(let count) = bodyLength {
                    fields.add(name: "Content-Length", value: String(count))
                }
            } else {
                switch bodyLength {
                case .known(let count):
                    framing = .contentLength(count)
                    remainingBytes = count
                    fields.add(name: "Content-Length", value: String(count))
                case .streaming where version == .http1_1:
                    framing = .chunked
                    fields.add(name: "Transfer-Encoding", value: "chunked")
                case .streaming:
                    framing = .closeDelimited
                }
            }
            let requestedClose = fields["connection"].contains { value in
                value.split(separator: ",").contains { http1ConnectionOption($0) == "close" }
            }
            // HTTP/1.0 persistence is deliberately not negotiated in the initial native codec.
            let closes = closeConnection || requestedClose || version == .http1_0 || framing == .closeDelimited
            fields.remove(name: "connection")
            if closes { fields.add(name: "Connection", value: "close") }
            var output = Bytes()
            try append("HTTP/1.\(version.minor) \(status.code) \(status.reasonPhrase)", to: &output)
            try appendCRLF(to: &output)
            for field in fields { try appendField(name: field.name, value: field.value, to: &output) }
            try appendCRLF(to: &output)
            state = .body(framing)
            return Head(bytes: output, framing: framing, closesConnection: closes)
        } catch {
            state = .failed
            throw error
        }
    }

    mutating func encodeBody(_ body: HTTPBody) throws(Failure) -> Bytes {
        do throws(Failure) {
            guard case .body(let framing) = state else { throw Failure.invalidState }
            let bytes = body.storage
            guard bytes.count <= maximumChunkBytes else { throw Failure.chunkTooLarge }
            if bytes.isEmpty { return Bytes() }
            switch framing {
            case .suppressed: throw Failure.bodyForbidden
            case .contentLength:
                guard bytes.count <= remainingBytes else { throw Failure.bodyLengthMismatch }
                remainingBytes -= bytes.count
                return bytes
            case .chunked:
                var result = Bytes("\(String(bytes.count, radix: 16))\r\n".utf8)
                result.append(contentsOf: bytes)
                result.append(contentsOf: [13, 10])
                return result
            case .closeDelimited: return bytes
            }
        } catch {
            state = .failed
            throw error
        }
    }

    mutating func encodeEnd(trailers: HTTPHeaders = .init()) throws(Failure) -> Bytes {
        do throws(Failure) {
            guard case .body(let framing) = state else { throw Failure.invalidState }
            var output = Bytes()
            switch framing {
            case .contentLength:
                guard remainingBytes == 0 else { throw Failure.bodyLengthMismatch }
                guard trailers.isEmpty else { throw Failure.trailersForbidden }
            case .chunked:
                try append("0", to: &output)
                try appendCRLF(to: &output)
                for field in trailers {
                    // Initial encoder accepts only these metadata fields.
                    // Broader trailer semantics can be added without weakening framing rules.
                    guard ["digest", "content-digest", "repr-digest", "server-timing"].contains(field.name.lowercased())
                    else { throw Failure.trailersForbidden }
                    try appendField(name: field.name, value: field.value, to: &output)
                }
                try appendCRLF(to: &output)
            case .suppressed, .closeDelimited:
                guard trailers.isEmpty else { throw Failure.trailersForbidden }
            }
            state = .finished
            return output
        } catch {
            state = .failed
            throw error
        }
    }

    private func appendField(name: String, value: String, to output: inout Bytes) throws(Failure) {
        guard !name.isEmpty, name.utf8.allSatisfy(isHTTPTokenByte) else { throw Failure.invalidField }
        try append(name, to: &output)
        try append(": ", to: &output)
        try append(value, to: &output)
        try appendCRLF(to: &output)
    }

    private func append(_ string: String, to output: inout Bytes) throws(Failure) {
        // Match the decoder's one-scalar-per-octet representation, without lossy UTF-8 conversion.
        for scalar in string.unicodeScalars {
            guard scalar.value == 9 || (32...255).contains(scalar.value) && scalar.value != 127
            else { throw Failure.invalidField }
            guard output.count < maximumHeadBytes else { throw Failure.headersTooLarge }
            output.append(UInt8(scalar.value))
        }
    }

    private func appendCRLF(to output: inout Bytes) throws(Failure) {
        guard maximumHeadBytes - output.count >= 2 else { throw Failure.headersTooLarge }
        output.append(contentsOf: [13, 10])
    }
}
