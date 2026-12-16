import Foundation
import Testing
@testable import WebPortingKit

@Suite("Owned incremental HTTP/1 request decoder")
struct HTTP1RequestDecoderTests {
    private struct Message {
        var head: HTTPRequestHead
        var framing: HTTP1RequestDecoder.Framing
        var body: Data = Data()
        var trailers: HTTPHeaders = .init()
        var ended: Bool = false
    }

    private func decode(_ fragments: [Data], limits: HTTP1RequestDecoder.Limits = .init()) throws -> [Message] {
        var decoder = try HTTP1RequestDecoder(limits: limits)
        var messages: [Message] = []
        for fragment in fragments {
            var cursor = 0
            while let event = try decoder.next(in: fragment, cursor: &cursor) {
                switch event {
                case .head(let head, let framing): messages.append(Message(head: head, framing: framing))
                case .body(let body):
                    #expect(!messages.isEmpty)
                    #expect(body.count <= limits.maximumBodyChunkBytes)
                    messages[messages.count - 1].body.append(body.data)
                case .end(let trailers):
                    #expect(!messages.isEmpty)
                    messages[messages.count - 1].trailers = trailers
                    messages[messages.count - 1].ended = true
                }
            }
            #expect(cursor == fragment.count)
        }
        try decoder.finish()
        return messages
    }

    @Test func everyFragmentBoundaryAndPipelining() throws {
        let wire = Data(("POST /upload HTTP/1.1\r\nHost: localhost\r\nContent-Length: 5\r\n\r\nhello" +
                         "GET /next HTTP/1.1\r\nHost: localhost\r\n\r\n").utf8)
        for split in 0...wire.count {
            let messages = try decode([wire.prefix(split), wire.suffix(wire.count - split)])
            #expect(messages.count == 2)
            #expect(messages[0].body == Data("hello".utf8))
            #expect(messages[0].framing == .contentLength(5))
            #expect(messages[1].head.uri == "/next")
            #expect(messages.allSatisfy { $0.ended })
        }
        let messages = try decode(wire.map { Data([$0]) })
        #expect(messages.count == 2)
    }

    @Test func chunksExtensionsTrailersAndSlicedData() throws {
        let wire = Data(("POST / HTTP/1.1\r\nHost: localhost\r\nTransfer-Encoding: chunked\r\n\r\n" +
            "3;name=\"a\\\"b\"\r\nabc\r\n2; flag\r\nde\r\n0\r\nDigest: done\r\n\r\n").utf8)
        for split in 0...wire.count {
            let messages = try decode([wire.prefix(split), wire.suffix(wire.count - split)])
            #expect(messages.count == 1)
            #expect(messages[0].framing == .chunked)
            #expect(messages[0].body == Data("abcde".utf8))
            #expect(messages[0].trailers.first(name: "digest") == "done")
        }
        let prefixed = Data([0, 0]) + wire
        #expect(try decode([prefixed.dropFirst(2)]).count == 1)
    }

    @Test(arguments: [
        "Content-Length: 1\r\nTransfer-Encoding: chunked\r\n",
        "Content-Length: 1\r\nContent-Length: 1\r\n",
        "Content-Length: 1, 1\r\n", "Content-Length: +1\r\n", "Content-Length: -1\r\n",
        "Content-Length: 999999999999999999999999999999999\r\n",
        "Transfer-Encoding: gzip, chunked\r\n", "Transfer-Encoding: chunked, chunked\r\n",
        "Transfer-Encoding: chunked\r\nTransfer-Encoding: chunked\r\n",
        "Content-Length : 1\r\n", " Folded: x\r\n", "Invalid@: value\r\n",
        "X: a\u{0}b\r\n", "X: a\u{7f}b\r\n"
    ])
    func rejectsAmbiguousAndMalformedHeaders(_ fields: String) {
        #expect(throws: (any Error).self) {
            try decode([Data("POST / HTTP/1.1\r\nHost: localhost\r\n\(fields)\r\n".utf8)])
        }
    }

    @Test(arguments: [
        "GET / HTTP/1.1\r\n\r\n", "GET / HTTP/1.1\r\nHost: a\r\nHost: b\r\n\r\n",
        "GET / HTTP/1.1\r\nHost: \r\n\r\n", "GET / HTTP/1.1\r\nHost: a,b\r\n\r\n",
        "GET / HTTP/1.1\nHost: a\n\n", "GET / HTTP/1.1\rX",
        "GET  / HTTP/1.1\r\n\r\n", "GET / HTTP/2.0\r\n\r\n", "GET /#fragment HTTP/1.1\r\n\r\n",
        "POST / HTTP/1.0\r\nTransfer-Encoding: chunked\r\n\r\n"
    ])
    func rejectsInvalidRequestLinesAndHost(_ wire: String) {
        #expect(throws: (any Error).self) { try decode([Data(wire.utf8)]) }
    }

    @Test(arguments: ["g\r\n", "+1\r\n", "ffffffffffffffffffffffff\r\n", "1;\r\n",
                      "1;x=\r\n", "1;x=\"unterminated\r\n", "1\r\naX\r\n",
                      "0\r\nContent-Length: 1\r\n\r\n", "0\r\nHost: evil\r\n\r\n",
                      "0\r\nX-Hop: evil\r\n\r\n"])
    func rejectsMalformedChunks(_ suffix: String) {
        let head = "POST / HTTP/1.1\r\nHost: localhost\r\nTransfer-Encoding: chunked\r\nConnection: X-Hop\r\n\r\n"
        #expect(throws: (any Error).self) { try decode([Data((head + suffix).utf8)]) }
    }

    @Test func budgetsAndDemand() throws {
        var limits = HTTP1RequestDecoder.Limits()
        limits.maximumBodyChunkBytes = 2
        let wire = Data("POST / HTTP/1.1\r\nHost: a\r\nContent-Length: 5\r\n\r\nhello".utf8)
        #expect(try decode([wire], limits: limits)[0].body.count == 5)
        var decoder = try HTTP1RequestDecoder(limits: limits)
        var cursor = 0
        guard case .head = try decoder.next(in: wire, cursor: &cursor) else {
            Issue.record("Expected head before any body consumption")
            return
        }
        #expect(cursor == wire.count - 5)
        limits.maximumBodyBytes = 4
        #expect(throws: HTTP1RequestDecoder.Failure.bodyTooLarge) { try decode([wire], limits: limits) }
        limits.maximumHeadBytes = 10
        #expect(throws: HTTP1RequestDecoder.Failure.headTooLarge) { try decode([wire], limits: limits) }
        limits = .init()
        limits.maximumHeaderCount = 1
        #expect(throws: HTTP1RequestDecoder.Failure.tooManyHeaders) { try decode([wire], limits: limits) }
        limits.maximumBodyChunkBytes = 0
        #expect(throws: HTTP1RequestDecoder.Failure.invalidLimits) { try HTTP1RequestDecoder(limits: limits) }
    }

    @Test func eofAtEveryIncompletePositionAndFailureIsTerminal() throws {
        let wire = Data("POST / HTTP/1.1\r\nHost: a\r\nContent-Length: 3\r\n\r\nabc".utf8)
        for length in 1..<wire.count {
            #expect(throws: HTTP1RequestDecoder.Failure.unexpectedEOF) { try decode([wire.prefix(length)]) }
        }
        var decoder = try HTTP1RequestDecoder()
        var cursor = 0
        #expect(throws: HTTP1RequestDecoder.Failure.invalidLineEnding) {
            try decoder.next(in: Data([10]), cursor: &cursor)
        }
        cursor = 0
        #expect(throws: HTTP1RequestDecoder.Failure.decoderFailed) {
            try decoder.next(in: wire, cursor: &cursor)
        }
        var closed = try HTTP1RequestDecoder()
        try closed.finish()
        cursor = 0
        #expect(throws: HTTP1RequestDecoder.Failure.inputAfterEOF) { try closed.next(in: wire, cursor: &cursor) }
    }

    @Test func http10AndRawFieldOctets() throws {
        let wire = Data("GET / HTTP/1.0\r\nX-Raw: ".utf8) + Data([255]) + Data("\r\n\r\n".utf8)
        let message = try #require(decode([wire]).first)
        #expect(message.head.version == .http1_0)
        #expect(message.head.headers.first(name: "x-raw") == "ÿ")
    }
    @Test func exactBudgetBoundariesAndCumulativeChunks() throws {
        let head = "POST / HTTP/1.1\r\nHost: a\r\nTransfer-Encoding: chunked\r\n\r\n"
        let wire = Data((head + "2\r\nab\r\n2\r\ncd\r\n0\r\n\r\n").utf8)
        var limits = HTTP1RequestDecoder.Limits()
        limits.maximumHeadBytes = head.utf8.count
        limits.maximumChunkLineBytes = 3
        limits.maximumBodyBytes = 4
        #expect(try decode([wire], limits: limits)[0].body == Data("abcd".utf8))
        limits.maximumBodyBytes = 3
        #expect(throws: HTTP1RequestDecoder.Failure.bodyTooLarge) { try decode([wire], limits: limits) }
        limits.maximumBodyBytes = 4
        limits.maximumChunkLineBytes = 2
        #expect(throws: HTTP1RequestDecoder.Failure.headTooLarge) { try decode([wire], limits: limits) }
        limits.maximumChunkLineBytes = 3
        limits.maximumHeadBytes -= 1
        #expect(throws: HTTP1RequestDecoder.Failure.headTooLarge) { try decode([wire], limits: limits) }
    }

    @Test func chunkedEOFAndInvalidCursor() throws {
        let wire = Data("POST / HTTP/1.1\r\nHost: a\r\nTransfer-Encoding: chunked\r\n\r\n1\r\na\r\n0\r\nDigest: ok\r\n\r\n".utf8)
        for length in 1..<wire.count {
            #expect(throws: HTTP1RequestDecoder.Failure.unexpectedEOF) { try decode([wire.prefix(length)]) }
        }
        var decoder = try HTTP1RequestDecoder()
        var cursor = -1
        #expect(throws: HTTP1RequestDecoder.Failure.invalidCursor) { try decoder.next(in: wire, cursor: &cursor) }
    }

}
