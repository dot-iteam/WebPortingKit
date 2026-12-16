import Foundation
import Testing
@testable import WebPortingKit

@Suite("HTTP/2 header semantics")
struct HTTP2FieldsTests {
    private var base: HTTPHeaders { HTTPHeaders([(":method", "POST"), (":scheme", "https"), (":path", "/"), (":authority", "example.com")]) }

    @Test func preservesCookiesLengthAndTrailers() throws {
        var fields = base
        fields.add(name: "cookie", value: "a=1")
        fields.add(name: "cookie", value: "b=2")
        fields.add(name: "host", value: "example.com")
        fields.add(name: "content-length", value: "3")
        fields.add(name: "te", value: "trailers")
        let head = try HTTP2RequestFields.head(fields)
        #expect(head.headers.first(name: "cookie") == "a=1; b=2")
        #expect(head.headers.first(name: "content-length") == "3")
        #expect(head.headers["host"] == ["example.com"])
        #expect(try HTTP2RequestFields.trailers(["digest": "value"]).first(name: "digest") == "value")
    }

    @Test(arguments: ["connection", "proxy-connection", "keep-alive", "transfer-encoding", "upgrade", "Bad", "bad name", "", ":unknown"])
    func rejectsInvalidNames(_ name: String) {
        var fields = base
        fields.add(name: name, value: "x")
        #expect(throws: HTTP2Failure.self) { try HTTP2RequestFields.head(fields) }
    }

    @Test(arguments: [" x", "x ", "\tx", "x\t", "a\r\nb", "a\0b", "a\u{7f}b"])
    func rejectsInvalidValues(_ value: String) {
        var fields = base
        fields.add(name: "x", value: value)
        #expect(throws: HTTP2Failure.self) { try HTTP2RequestFields.head(fields) }
    }

    @Test(arguments: ["-1", "1,1", "", "a", "999999999999999999999999"])
    func rejectsInvalidLengths(_ length: String) {
        var fields = base
        fields.add(name: "content-length", value: length)
        #expect(throws: HTTP2Failure.self) { try HTTP2RequestFields.head(fields) }
    }

    @Test func pseudoHeadersAndAuthority() throws {
        let connect = try HTTP2RequestFields.head(HTTPHeaders([(":method", "CONNECT"), (":authority", "example.com:443")]))
        #expect(connect.method == .CONNECT)
        #expect(connect.uri == "example.com:443")
        #expect(try HTTP2RequestFields.head(HTTPHeaders([(":method", "OPTIONS"), (":scheme", "https"), (":path", "*")])).uri == "*")
        for fields in [
            [(":method", "CONNECT"), (":path", "/"), (":authority", "host")],
            [(":method", "GET"), (":method", "POST")],
            [("x", "y"), (":method", "GET")],
            [(":method", "GET"), (":scheme", "https"), (":path", "*")],
            [(":method", "GET"), (":scheme", "http"), (":path", "/")],
            [(":method", "GET"), (":scheme", "https"), (":path", "/"), (":authority", "a"), ("host", "b")]
        ] {
            #expect(throws: HTTP2Failure.self) { try HTTP2RequestFields.head(HTTPHeaders(fields)) }
        }
    }

    @Test(arguments: ["content-length", "host", "connection", "transfer-encoding", "upgrade", "te", ":status", "UPPER"])
    func rejectsForbiddenTrailers(_ name: String) {
        #expect(throws: HTTP2Failure.self) { try HTTP2RequestFields.trailers(HTTPHeaders([(name, "value")])) }
    }
}
