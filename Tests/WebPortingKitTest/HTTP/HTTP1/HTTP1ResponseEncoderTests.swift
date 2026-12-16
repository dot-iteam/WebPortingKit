import Foundation
import Testing
@testable import WebPortingKit

@Suite("Owned incremental HTTP/1 response encoder")
struct HTTP1ResponseEncoderTests {
    @Test func fixedLengthAndExactAccounting() throws {
        var encoder = try HTTP1ResponseEncoder()
        let head = try encoder.encodeHead(version: .http1_1, requestMethod: .GET, status: .ok,
                                          headers: ["Content-Length": "900", "Transfer-Encoding": "chunked"],
                                          bodyLength: .known(3))
        #expect(head.framing == .contentLength(3))
        #expect(!head.closesConnection)
        #expect(String(decoding: head.bytes, as: UTF8.self) == "HTTP/1.1 200 OK\r\nContent-Length: 3\r\n\r\n")
        #expect(try encoder.encodeBody(.init(string: "abc")) == Data("abc".utf8))
        #expect(try encoder.encodeEnd().isEmpty)
        #expect(throws: HTTP1ResponseEncoder.Failure.invalidState) { try encoder.encodeEnd() }
    }

    @Test func chunkedAndTrailers() throws {
        var encoder = try HTTP1ResponseEncoder()
        let head = try encoder.encodeHead(version: .http1_1, requestMethod: .POST, status: .ok,
                                          headers: .init(), bodyLength: .streaming)
        #expect(head.framing == .chunked)
        #expect(try encoder.encodeBody(.init()).isEmpty)
        #expect(try encoder.encodeBody(.init(string: "abc")) == Data("3\r\nabc\r\n".utf8))
        #expect(try encoder.encodeEnd(trailers: ["Digest": "done"]) == Data("0\r\nDigest: done\r\n\r\n".utf8))
    }

    @Test func http10StreamsRequireClose() throws {
        var encoder = try HTTP1ResponseEncoder()
        let head = try encoder.encodeHead(version: .http1_0, requestMethod: .GET, status: .ok,
                                          headers: ["Connection": "keep-alive"], bodyLength: .streaming)
        #expect(head.framing == .closeDelimited)
        #expect(head.closesConnection)
        #expect(String(decoding: head.bytes, as: UTF8.self).contains("Connection: close\r\n"))
        #expect(try encoder.encodeBody(.init(string: "abc")) == Data("abc".utf8))
        #expect(try encoder.encodeEnd().isEmpty)
    }

    @Test(arguments: [200, 204, 205, 304])
    func headNeverEmitsBody(_ statusCode: Int) throws {
        var encoder = try HTTP1ResponseEncoder()
        let head = try encoder.encodeHead(version: .http1_1, requestMethod: .HEAD,
                                          status: .init(statusCode: statusCode), headers: .init(), bodyLength: .known(3))
        #expect(head.framing == .suppressed)
        let text = String(decoding: head.bytes, as: UTF8.self)
        if statusCode == 204 { #expect(!text.contains("Content-Length")) }
        if statusCode == 205 { #expect(text.contains("Content-Length: 0")) }
        #expect(throws: HTTP1ResponseEncoder.Failure.bodyForbidden) { try encoder.encodeBody(.init(string: "a")) }
    }

    @Test func mismatchAndInvalidOrderAreTerminal() throws {
        var encoder = try HTTP1ResponseEncoder()
        _ = try encoder.encodeHead(version: .http1_1, requestMethod: .GET, status: .ok,
                                   headers: .init(), bodyLength: .known(2))
        #expect(throws: HTTP1ResponseEncoder.Failure.bodyLengthMismatch) { try encoder.encodeEnd() }
        #expect(throws: HTTP1ResponseEncoder.Failure.invalidState) { try encoder.encodeBody(.init(string: "ab")) }
        var overflow = try HTTP1ResponseEncoder()
        _ = try overflow.encodeHead(version: .http1_1, requestMethod: .GET, status: .ok,
                                    headers: .init(), bodyLength: .known(1))
        #expect(throws: HTTP1ResponseEncoder.Failure.bodyLengthMismatch) { try overflow.encodeBody(.init(string: "ab")) }
    }

    @Test(arguments: ["a\r\nInjected: yes", "a\u{0}", "a\u{7f}", "😀"])
    func rejectsInvalidFields(_ value: String) throws {
        var encoder = try HTTP1ResponseEncoder()
        #expect(throws: HTTP1ResponseEncoder.Failure.invalidField) {
            try encoder.encodeHead(version: .http1_1, requestMethod: .GET, status: .ok,
                                   headers: ["X": value], bodyLength: .known(0))
        }
    }

    @Test func limitsAndForbiddenTrailers() throws {
        var smallHead = try HTTP1ResponseEncoder(maximumHeadBytes: 8)
        #expect(throws: HTTP1ResponseEncoder.Failure.headersTooLarge) {
            try smallHead.encodeHead(version: .http1_1, requestMethod: .GET, status: .ok,
                                     headers: .init(), bodyLength: .streaming)
        }
        var smallChunk = try HTTP1ResponseEncoder(maximumChunkBytes: 1)
        _ = try smallChunk.encodeHead(version: .http1_1, requestMethod: .GET, status: .ok,
                                      headers: .init(), bodyLength: .streaming)
        #expect(throws: HTTP1ResponseEncoder.Failure.chunkTooLarge) { try smallChunk.encodeBody(.init(string: "ab")) }
        var trailers = try HTTP1ResponseEncoder()
        _ = try trailers.encodeHead(version: .http1_1, requestMethod: .GET, status: .ok,
                                    headers: .init(), bodyLength: .streaming)
        #expect(throws: HTTP1ResponseEncoder.Failure.trailersForbidden) {
            try trailers.encodeEnd(trailers: ["Content-Length": "4"])
        }
    }
}
