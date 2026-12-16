import Foundation
import Testing
@testable import WebPortingKit

@Suite("HTTP/1 one-byte wire fixtures")
struct HTTP1WireFixtureTests {
    @Test(arguments: [
        "GET / HTTP/1.1\r\nHost: example.com\r\nX-Item: a\r\nX-Item: b\r\n\r\n",
        "POST /form HTTP/1.1\r\nHost: example.com\r\nContent-Length: 4\r\n\r\ndata",
        "POST / HTTP/1.1\r\nHost: example.com\r\nTransfer-Encoding: chunked\r\n\r\n2\r\nab\r\n2\r\ncd\r\n0\r\nDigest: done\r\n\r\n",
        "OPTIONS * HTTP/1.1\r\nHost: example.com\r\n\r\n",
        "GET / HTTP/1.0\r\n\r\n"
    ])
    func validMessagesPreserveWireValues(_ wire: String) throws {
        var owned = try HTTP1RequestDecoder()
        var ownedBody = Data()
        var ownedHead: WebPortingKit.HTTPRequestHead?
        var ownedTrailers = WebPortingKit.HTTPHeaders()
        var ownedEnd = false
        // One-byte delivery exercises partial request lines, headers, chunks and trailers.
        for byte in wire.utf8 {
            var cursor = 0
            while let event = try owned.next(in: Data([byte]), cursor: &cursor) {
                switch event {
                case .head(let head, _): ownedHead = head
                case .body(let body): ownedBody.append(body.data)
                case .end(let trailers): ownedTrailers = trailers; ownedEnd = true
                }
            }
        }
        try owned.finish()
        let lhs = try #require(ownedHead)
        let lines = wire.components(separatedBy: "\r\n")
        let requestLine = lines[0].split(separator: " ")
        #expect(lhs.method.rawValue == String(requestLine[0]))
        #expect(lhs.uri == String(requestLine[1]))
        #expect(lhs.version == (wire.contains("HTTP/1.0") ? .http1_0 : .http1_1))
        if wire.contains("X-Item:") { #expect(lhs.headers["x-item"] == ["a", "b"]) }
        if wire.contains("Host:") { #expect(lhs.headers.first(name: "host") == "example.com") }
        let expectedBody = wire.contains("chunked") ? "abcd" : (wire.contains("Content-Length") ? "data" : "")
        #expect(ownedBody == Data(expectedBody.utf8))
        #expect(ownedTrailers.first(name: "digest") == (wire.contains("chunked") ? "done" : nil))
        #expect(ownedEnd)
    }
}
