import Foundation
import Testing
@testable import WebPortingKit

@Suite("Security and protocol regressions")
struct HardeningTests {
    @Test("cookie Max-Age rejects values that cannot be represented", arguments: [Double.nan, .infinity, -.infinity, Double.greatestFiniteMagnitude, Double(Int.max)])
    func invalidMaxAge(_ value: Double) {
        var headers = HTTPHeaders()
        headers.add(cookie: ResponseCookie(name: "session", value: "value", options: .maxAge(value)))
        #expect(headers["set-cookie"].isEmpty)
    }

    @Test("TLS with an empty certificate fails closed")
    func emptyCertificate() throws {
        let key = try #require(Bundle.module.url(forResource: "sample-key", withExtension: "pem"))
        #expect(throws: (any Error).self) {
            try validateNativeTLS(identity: .pair(privateKey: .url(key), certificate: .data(Data())), mode: .http1)
        }
    }

    @Test("bodyless statuses suppress application bodies", arguments: [204, 304])
    func bodylessStatus(_ code: Int) {
        var response = HTTPResponse(status: .init(statusCode: code), body: HTTPBody(string: "forbidden"))
        response.trailers = HTTPHeaders([("x-extra", "value")])
        prepareHTTPResponse(&response, method: .GET, version: .http1_1)
        #expect(response.body == nil)
        #expect(response.trailers == nil)
        #expect(response.headers.first(name: "content-length") == nil)
    }

    @Test("HEAD preserves explicit representation size")
    func headLength() {
        var response = HTTPResponse(headers: HTTPHeaders([("content-length", "42")]))
        prepareHTTPResponse(&response, method: .HEAD, version: .http1_1)
        #expect(response.headers.first(name: "content-length") == "42")
    }

    @Test("HTTP/1 trailers use unambiguous chunked framing")
    func trailerFraming() {
        var response = HTTPResponse(body: HTTPBody(string: "hello"))
        response.trailers = HTTPHeaders([("x-checksum", "value")])
        prepareHTTPResponse(&response, method: .GET, version: .http1_1)
        #expect(response.headers.first(name: "content-length") == nil)
        #expect(response.headers.first(name: "transfer-encoding") == "chunked")
    }

    @Test("header injection is replaced with an empty server error")
    func headerInjection() {
        var response = HTTPResponse(redirect: "/safe\r\nX-Injected: true")
        prepareHTTPResponse(&response, method: .GET, version: .http1_1)
        #expect(response.status == .internalServerError)
        #expect(response.headers.first(name: "location") == nil)
    }

    @Test("conditional cache validation is limited to GET and HEAD")
    func cacheMethods() throws {
        let url = try #require(URL(string: "/resource"))
        let request = HTTPRequest(url: url, method: .POST, headers: HTTPHeaders([("if-none-match", "\"v1\"")]), body: nil, trailers: nil, cookies: [:])
        #expect(!isNotModified(request: request, validators: .init(eTag: HTTPETag("\"v1\""))))
    }

    @Test("ETags preserve quoted commas and repeated header fields")
    func entityTags() {
        let headers = HTTPHeaders([("if-none-match", "\"other\""), ("if-none-match", "W/\"a,b\"")])
        #expect(headers.matches(ifNoneMatch: headers.ifNoneMatch ?? "", currentETag: HTTPETag("\"a,b\"")))
    }

    @Test("application body limits also cover unknown routes")
    func unmatchedBodyLimit() {
        let handler = DefaultHTTPRoutingHandler(maximumBodySize: 8)
        let head = HTTPRequestHead(version: .http1_1, method: .POST, uri: "/missing")
        #expect(handler.maximumBodySize(for: head) == 8)
    }

    private struct Form: Decodable { let field: String }

    @Test("multipart boundary prefixes remain part of file data")
    func boundaryPrefix() throws {
        let value = "first\r\n--abcXYZ\r\nlast"
        let body = Data(("--abc\r\nContent-Disposition: form-data; name=\"field\"\r\n\r\n" + value + "\r\n--abc--\r\n").utf8)
        let stream = try #require(MultipartFormStream(data: body, contentType: "multipart/form-data; boundary=abc"))
        #expect(try MultipartFormDecoding(stream: stream).decode(Form.self).field == value)
    }

    @Test("multipart rejects a truncated suffix even after a valid part")
    func truncatedMultipart() throws {
        let body = Data("--abc\r\nContent-Disposition: form-data; name=\"field\"\r\n\r\nvalid\r\n--abc\r\nContent-Disposition: form-data; name=\"other\"\r\n\r\ntruncated".utf8)
        let stream = try #require(MultipartFormStream(data: body, contentType: "multipart/form-data; boundary=abc"))
        #expect(throws: DecodingError.self) { try MultipartFormDecoding(stream: stream).decode(Form.self) }
    }

    @Test("multipart ignores epilogue after closing boundary")
    func multipartEpilogue() throws {
        let body = Data("--abc\r\nContent-Disposition: form-data; name=\"field\"\r\n\r\nvalid\r\n--abc--\r\nContent-Disposition: form-data; name=\"field\"\r\n\r\nforged\r\n--abc--".utf8)
        var stream = try #require(MultipartFormStream(data: body, contentType: "multipart/form-data; boundary=abc"))
        #expect(stream.next()?.description == "valid")
        #expect(stream.next() == nil)
        #expect(!stream.isMalformed)
    }

    @Test("multipart rejects ambiguous content types", arguments: [
        "multipart/form-dataXYZ; boundary=abc",
        "multipart/form-data; boundary=abc; boundary=def",
        "multipart/form-data; boundary=\"abc\r\n\""
    ])
    func invalidContentType(_ contentType: String) {
        #expect(MultipartFormStream(data: Data("--abc--".utf8), contentType: contentType) == nil)
    }

    @Test("form decoding rejects invalid UTF-8")
    func invalidUTF8() throws {
        let request = HTTPRequest(url: try #require(URL(string: "/")), method: .POST,
            headers: HTTPHeaders([("content-type", "application/x-www-form-urlencoded")]),
            body: HTTPBody(bytes: Array("field=".utf8) + [0xFF]), trailers: nil, cookies: [:])
        let decoded: Form? = request.getForm()
        #expect(decoded == nil)
    }
}
