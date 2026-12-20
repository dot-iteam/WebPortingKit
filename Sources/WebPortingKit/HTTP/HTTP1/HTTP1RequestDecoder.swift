/// Incremental request parser shared by the native OS transports.
/// Each call consumes only enough input to return one event. The caller retains unread bytes.
struct HTTP1RequestDecoder: Sendable {
    typealias Bytes = HTTPBody.Storage

    struct Limits: Sendable {
        var maximumHeadBytes: Int = 32 * 1024
        var maximumHeaderCount: Int = 100
        var maximumBodyBytes: Int = 16 * 1024 * 1024
        var maximumBodyChunkBytes: Int = 64 * 1024
        var maximumChunkLineBytes: Int = 1024
    }

    enum Framing: Sendable, Equatable {
        case none
        case contentLength(Int)
        case chunked
    }

    enum Event: Sendable {
        case head(HTTPRequestHead, Framing)
        case body(HTTPBody)
        case end(HTTPHeaders)
    }

    enum Failure: Error, Equatable {
        case invalidLimits, invalidCursor, invalidLineEnding, invalidRequestLine
        case unsupportedVersion, invalidRequestTarget, invalidHeader, invalidHost, ambiguousFraming
        case invalidContentLength, unsupportedTransferEncoding, invalidChunkSize
        case invalidChunkExtension, forbiddenTrailer, headTooLarge, tooManyHeaders
        case bodyTooLarge, unexpectedEOF, decoderFailed, inputAfterEOF
    }

    private enum State: Sendable {
        case requestLine, headers, fixedBody(Int), chunkSize, chunkBody(Int)
        case chunkCR, chunkLF, trailers, end, failed, closed
    }

    private let limits: Limits
    private var state: State = .requestLine
    private var line: [UInt8] = []
    private var awaitingLF: Bool = false
    private var chunkLineBytes: Int = 0
    private var headBytes: Int = 0
    private var bodyBytes: Int = 0
    private(set) var head: HTTPRequestHead = .init(method: .GET, uri: "")
    private var trailers: HTTPHeaders = .init()

    private var bodyLimit: Int

    init(limits: Limits = .init()) throws(Failure) {
        self.bodyLimit = limits.maximumBodyBytes
        guard limits.maximumHeadBytes > 0, limits.maximumHeaderCount > 0,
              limits.maximumBodyBytes >= 0, limits.maximumBodyChunkBytes > 0,
              limits.maximumChunkLineBytes > 0 else { throw Failure.invalidLimits }
        self.limits = limits
    }

    /// Called immediately after a validated head, before consuming body bytes.
    /// Enforce the declared length or chunk size before allocating a body fragment.
    mutating func constrainBody(to maximum: Int) throws(Failure) {
        bodyLimit = max(0, min(bodyLimit, maximum))
        if case .fixedBody(let length) = state, length > bodyLimit {
            state = .failed
            throw Failure.bodyTooLarge
        }
    }

    /// `cursor` is an offset from `input.startIndex`, including for Data slices.
    /// nil means more bytes are needed. Drain events with empty input before calling finish().
    /// On any error, the connection must close; a failed decoder cannot be reused.
    mutating func next(in input: Bytes, cursor: inout Int) throws(Failure) -> Event? {
        do throws(Failure) {
            guard cursor >= 0, cursor <= input.count else { throw Failure.invalidCursor }
            return try decode(input, cursor: &cursor)
        } catch {
            state = .failed
            line.removeAll(keepingCapacity: false)
            head.headers = .init()
            trailers = .init()
            throw error
        }
    }

    /// EOF is valid only between complete messages, after the end event has been consumed.
    mutating func finish() throws(Failure) {
        switch state {
        case .requestLine where line.isEmpty && !awaitingLF:
            state = .closed
        case .closed:
            return
        case .failed:
            throw Failure.decoderFailed
        default:
            state = .failed
            throw Failure.unexpectedEOF
        }
    }

    private mutating func decode(_ input: Bytes, cursor: inout Int) throws(Failure) -> Event? {
        while true {
            switch state {
            case .failed: throw Failure.decoderFailed
            case .closed:
                guard cursor == input.count else { throw Failure.inputAfterEOF }
                return nil
            case .end:
                let result = trailers
                trailers = .init()
                head = .init(method: .GET, uri: "")
                headBytes = 0
                bodyBytes = 0
                state = .requestLine
                return .end(result)
            case .fixedBody(let remaining), .chunkBody(let remaining):
                guard cursor < input.count else { return nil }
                let count = min(remaining, limits.maximumBodyChunkBytes, input.count - cursor)
                let start = input.index(input.startIndex, offsetBy: cursor)
                let body = HTTPBody(storage: Bytes(input[start..<(start + count)]))
                cursor += count
                switch state {
                case .fixedBody: state = count == remaining ? .end : .fixedBody(remaining - count)
                default: state = count == remaining ? .chunkCR : .chunkBody(remaining - count)
                }
                return .body(body)
            case .chunkCR, .chunkLF:
                guard cursor < input.count else { return nil }
                let byte = input[input.index(input.startIndex, offsetBy: cursor)]
                cursor += 1
                if case .chunkCR = state {
                    guard byte == 13 else { throw Failure.invalidLineEnding }
                    state = .chunkLF
                } else {
                    guard byte == 10 else { throw Failure.invalidLineEnding }
                    state = .chunkSize
                }
            case .requestLine, .headers, .chunkSize, .trailers:
                guard cursor < input.count else { return nil }
                let byte = input[input.index(input.startIndex, offsetBy: cursor)]
                cursor += 1
                if case .chunkSize = state {
                    guard chunkLineBytes < limits.maximumChunkLineBytes else { throw Failure.headTooLarge }
                    chunkLineBytes += 1
                } else {
                    guard headBytes < limits.maximumHeadBytes else { throw Failure.headTooLarge }
                    headBytes += 1
                }
                if awaitingLF {
                    guard byte == 10 else { throw Failure.invalidLineEnding }
                    awaitingLF = false
                    chunkLineBytes = 0
                    let completeLine = line
                    line = []
                    if let event = try processLine(completeLine) { return event }
                } else if byte == 13 {
                    awaitingLF = true
                } else {
                    guard byte != 10 else { throw Failure.invalidLineEnding }
                    line.append(byte)
                }
            }
        }
    }

    private mutating func processLine(_ bytes: [UInt8]) throws(Failure) -> Event? {
        switch state {
        case .requestLine:
            let parts = bytes.split(separator: 32, maxSplits: 3, omittingEmptySubsequences: false)
            guard parts.count == 3, !parts[0].isEmpty, parts[0].allSatisfy(isHTTPTokenByte),
                  !parts[1].isEmpty, parts[1].allSatisfy({ $0 > 32 && $0 < 127 }),
                  !parts[1].contains(35) else { throw Failure.invalidRequestLine }
            let version: HTTPVersion
            switch String(decoding: parts[2], as: UTF8.self) {
            case "HTTP/1.1": version = .http1_1
            case "HTTP/1.0": version = .http1_0
            default: throw Failure.unsupportedVersion
            }
            head = .init(version: version,
                         method: .init(rawValue: String(decoding: parts[0], as: UTF8.self)),
                         uri: String(decoding: parts[1], as: UTF8.self))
            do { _ = try HTTP1RequestTarget(head.uri, method: head.method) }
            catch { throw Failure.invalidRequestTarget }
            state = .headers
        case .headers:
            if bytes.isEmpty {
                bodyLimit = limits.maximumBodyBytes
                let framing = try determineFraming()
                switch framing {
                case .none, .contentLength(0): state = .end
                case .contentLength(let count): state = .fixedBody(count)
                case .chunked: state = .chunkSize
                }
                return .head(head, framing)
            }
            guard head.headers.count < limits.maximumHeaderCount else { throw Failure.tooManyHeaders }
            let field = try Self.parseField(bytes)
            head.headers.add(name: field.name, value: field.value)
        case .chunkSize:
            let count = try Self.parseChunkSize(bytes)
            guard count <= bodyLimit - bodyBytes else { throw Failure.bodyTooLarge }
            bodyBytes += count
            state = count == 0 ? .trailers : .chunkBody(count)
            if count == 0 { headBytes = 0 }
        case .trailers:
            if bytes.isEmpty { state = .end; return nil }
            guard trailers.count < limits.maximumHeaderCount else { throw Failure.tooManyHeaders }
            let field = try Self.parseField(bytes)
            // These fields can alter framing, routing, authentication, or payload interpretation.
            let name = field.name.lowercased()
            let connectionSpecific = head.headers["connection"].contains { value in
                value.split(separator: ",").contains { http1ConnectionOption($0) == name }
            }
            guard !Self.forbiddenTrailerNames.contains(name), !connectionSpecific else { throw Failure.forbiddenTrailer }
            trailers.add(name: field.name, value: field.value)
        default: throw Failure.decoderFailed
        }
        return nil
    }

    private func determineFraming() throws(Failure) -> Framing {
        let hosts = head.headers["host"]
        guard hosts.count <= 1, head.version != .http1_1 || hosts.count == 1,
              hosts.allSatisfy({ HTTP1RequestTarget.validAuthority($0) })
        else { throw Failure.invalidHost }
        let lengths = head.headers["content-length"]
        let encodings = head.headers["transfer-encoding"]
        guard lengths.isEmpty || encodings.isEmpty else { throw Failure.ambiguousFraming }
        if !encodings.isEmpty {
            guard head.version == .http1_1, encodings.count == 1,
                  encodings[0].lowercased() == "chunked" else { throw Failure.unsupportedTransferEncoding }
            return .chunked
        }
        guard !lengths.isEmpty else { return .none }
        // Deliberately reject even equal duplicate lengths instead of normalizing them.
        guard lengths.count == 1 else { throw Failure.ambiguousFraming }
        let count = try Self.parseNumber(Array(lengths[0].utf8), radix: 10, failure: .invalidContentLength)
        guard count <= bodyLimit else { throw Failure.bodyTooLarge }
        return .contentLength(count)
    }

    private static let forbiddenTrailerNames: Set<String> = [
        "content-length", "transfer-encoding", "host", "connection", "trailer", "te", "upgrade",
        "authorization", "proxy-authorization", "cookie", "content-type", "content-encoding", "content-range", "expect"
    ]

    private struct Field {
        let name: String
        let value: String
    }

    private static func parseField(_ bytes: [UInt8]) throws(Failure) -> Field {
        guard let colon = bytes.firstIndex(of: 58), colon > 0,
              bytes[..<colon].allSatisfy(isHTTPTokenByte) else { throw Failure.invalidHeader }
        var value = bytes[(colon + 1)...]
        guard value.allSatisfy({ $0 == 9 || ($0 >= 32 && $0 != 127) }) else { throw Failure.invalidHeader }
        // Preserve arbitrary field octets reversibly; wire values are not necessarily UTF-8.
        while let byte = value.first, byte == 32 || byte == 9 { value = value.dropFirst() }
        while let byte = value.last, byte == 32 || byte == 9 { value = value.dropLast() }
        var text = String()
        for byte in value { text.unicodeScalars.append(UnicodeScalar(byte)) }
        return Field(name: String(decoding: bytes[..<colon], as: UTF8.self), value: text)
    }

    private static func parseNumber(_ bytes: [UInt8], radix: Int, failure: Failure) throws(Failure) -> Int {
        guard !bytes.isEmpty else { throw failure }
        var result: Int = 0
        for byte in bytes {
            let digit: Int
            switch byte {
            case 48...57: digit = Int(byte - 48)
            case 65...70: digit = Int(byte - 65) + 10
            case 97...102: digit = Int(byte - 97) + 10
            default: throw failure
            }
            guard digit < radix, result <= (Int.max - digit) / radix else { throw failure }
            result = result * radix + digit
        }
        return result
    }

    private static func parseChunkSize(_ bytes: [UInt8]) throws(Failure) -> Int {
        let sizeEnd = bytes.firstIndex(where: { $0 == 59 || $0 == 32 || $0 == 9 }) ?? bytes.endIndex
        let size = try parseNumber(Array(bytes[..<sizeEnd]), radix: 16, failure: .invalidChunkSize)
        var index = sizeEnd
        func skipWhitespace() { while index < bytes.count && (bytes[index] == 32 || bytes[index] == 9) { index += 1 } }
        while index < bytes.count {
            skipWhitespace()
            guard index < bytes.count, bytes[index] == 59 else { throw Failure.invalidChunkExtension }
            index += 1
            skipWhitespace()
            let start = index
            while index < bytes.count && isHTTPTokenByte(bytes[index]) { index += 1 }
            guard index > start else { throw Failure.invalidChunkExtension }
            skipWhitespace()
            if index < bytes.count && bytes[index] == 61 {
                index += 1
                skipWhitespace()
                if index < bytes.count && bytes[index] == 34 {
                    index += 1
                    var closed = false
                    while index < bytes.count {
                        let byte = bytes[index]
                        index += 1
                        if byte == 34 { closed = true; break }
                        if byte == 92 {
                            guard index < bytes.count else { throw Failure.invalidChunkExtension }
                            let escaped = bytes[index]
                            guard escaped == 9 || (escaped >= 32 && escaped != 127) else { throw Failure.invalidChunkExtension }
                            index += 1
                        } else {
                            guard byte == 9 || (byte >= 32 && byte != 127) else { throw Failure.invalidChunkExtension }
                        }
                    }
                    guard closed else { throw Failure.invalidChunkExtension }
                } else {
                    let valueStart = index
                    while index < bytes.count && isHTTPTokenByte(bytes[index]) { index += 1 }
                    guard index > valueStart else { throw Failure.invalidChunkExtension }
                }
            }
        }
        return size
    }

}
