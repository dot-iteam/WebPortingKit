import Foundation
import Testing
import WebPortingKit

@Suite("Portable buffered application APIs")
struct PortableBodyTests {
    @Test func routerAcceptsBufferedBodyClosures() async throws {
        var app = HTTPApplication()
        let body = HTTPBody(bytes: [0, 255, 10])
        app.get("raw") { _ in body }
        app.post("raw") { _ in body }
        app.put("raw") { _ in body }
        app.delete("raw") { _ in body }
        app.method(method: .PATCH, "raw") { _ in body }
        app.matchGet("prefix") { _ in body }
        app.matchPost("prefix") { _ in body }
        app.matchPut("prefix") { _ in body }
        app.matchDelete("prefix") { _ in body }
        app.matchMethod(method: .PATCH, "prefix") { _ in body }
        app.notFound { _ in body }

        for method in [HTTPMethod.GET, .POST, .PUT, .DELETE, .PATCH] {
            for target in ["/raw", "/prefix/child", "/missing"] {
                let request = try #require(HTTPRequest(target: target, method: method))
                var context = HTTPContext(request: request)
                context.response.headers.add(name: "x-middleware", value: "preserved")
                _ = try await app.handler.routeWithDecision(context: &context)
                #expect(context.response.status == (target == "/missing" ? .notFound : .ok))
                #expect(context.response.headers.first(name: "content-type") == "application/octet-stream")
                #expect(context.response.headers.first(name: "x-middleware") == "preserved")
                #expect(context.response.body?.bytes == [0, 255, 10])
            }
        }
        #expect(body.http(type: .bin).body == body)
        #expect(httpContent(type: "example/custom", body: { nil }).body == nil)
    }

    @Test func requestAndFormHelpers() async throws {
        let fieldRequest = try #require(HTTPRequest(
            target: "//entry/%61?q=x%2By", method: .POST,
            headers: ["content-type": "Application/X-WWW-Form-Urlencoded; charset=utf-8"],
            body: HTTPBody(string: "name=one+two&name=three%2Bfour")
        ))
        #expect(fieldRequest.path == ["/", "entry", "a"])
        #expect(fieldRequest.query == "q=x%2By")
        #expect(try await fieldRequest.formFields(upTo: 100) == ["name": ["one two", "three+four"]])
        let count = try await fieldRequest.decodeBody(upTo: 100) { body, mediaType in
            #expect(mediaType == "application/x-www-form-urlencoded")
            return body.count
        }
        #expect(count == fieldRequest.body?.count)
        await #expect(throws: HTTPBodyStreamError.limitExceeded) {
            try await fieldRequest.formFields(upTo: 1)
        }
        #expect(try await fieldRequest.multipartParts(upTo: 100) == nil)
        #expect(HTTPRequest(target: "/%FF", method: .GET) == nil)
        #expect(HTTPRequest(target: "https://host/path", method: .GET) == nil)
        #expect(HTTPRequest(target: "*", method: .OPTIONS)?.path == ["*"])
    }

    @Test func rejectsMalformedMultipartAfterAValidPart() async throws {
        let base = "--w\r\nContent-Disposition: form-data; name=f\r\n\r\n"
        var bytes = Array(base.utf8) + [0, 255] + Array("\r\n--w--".utf8)
        let headers: HTTPHeaders = ["content-type": "multipart/form-data; boundary=w"]
        let valid = try #require(HTTPRequest(target: "/", method: .POST, headers: headers, body: HTTPBody(bytes: bytes)))
        #expect(try await valid.multipartParts(upTo: 100)?.first?.body?.bytes == [0, 255])
        await #expect(throws: HTTPBodyStreamError.limitExceeded) {
            try await valid.multipartParts(upTo: 100, maximumParts: 0)
        }
        bytes.removeLast(2)
        bytes += Array("\r\ninvalid\r\n\r\n--w--".utf8)
        let invalid = try #require(HTTPRequest(target: "/", method: .POST, headers: headers, body: HTTPBody(bytes: bytes)))
        #expect(try await invalid.multipartParts(upTo: 100) == nil)
    }

    @Test func dateCacheAndCookieHelpers() async throws {
        for (value, stamp) in [
            ("Thu, 01 Jan 1970 00:00:00 GMT", Int64(0)),
            ("Wed, 31 Dec 1969 23:59:59 GMT", -1),
            ("Tue, 29 Feb 2000 00:00:00 GMT", 951_782_400),
            ("Tue, 14 Nov 2023 22:13:20 GMT", 1_700_000_000)
        ] {
            #expect(HTTPDate.unixSeconds(from: value) == stamp)
            #expect(HTTPDate.string(unixSeconds: stamp) == value)
        }
        #expect(HTTPDate.unixSeconds(from: "Mon, 29 Feb 1900 00:00:00 GMT") == nil)
        #expect(HTTPDate.unixSeconds(from: "Fri, 01 Jan 1970 00:00:00 GMT") == nil)
        #expect(HTTPDate.string(unixSeconds: .min) == nil)
        #expect(HTTPDate.string(unixSeconds: .max) == nil)
        var headers = HTTPHeaders()
        headers.add(cookie: .init(name: "demo", value: "1", options: .expiresAtUnixSeconds(0)))
        #expect(headers.first(name: "set-cookie") == "demo=1; Expires=Thu, 01 Jan 1970 00:00:00 GMT")
        let modified = try #require(HTTPLastModified(unixSeconds: 0))
        #expect(modified.unixSeconds == 0)
        let request = try #require(HTTPRequest(target: "/", method: .GET, headers: ["If-Modified-Since": modified.headerValue]))
        #expect(request.headers.ifModifiedSinceUnixSeconds == 0)
        #expect(isNotModified(request: request, validators: .init(lastModified: modified)))
    }

    @Test func foundationAdaptersPreserveByteValues() async throws {
        var part = MultipartFile(headers: [:], body: HTTPBody(bytes: [1]))
        part.data = Data([2])
        #expect(part.body?.bytes == [2])
        part.data = nil
        #expect(part.body == nil)

        let raw = Data("--boundary--".utf8)
        let parser = try #require(MultipartFormStream(data: raw, contentType: "multipart/form-data; boundary=boundary"))
        #expect(parser.data == raw)
        #expect(parser.boundary == Data("\r\n--boundary".utf8))

        let asset = EmbeddedHTTPResource(id: "data", mimeType: "text/plain", bytes: [9])
        #expect(asset.data() == Data([9]))
        let store = EmbeddedResourceMetadataStore()
        let source = HTTPETagSource.generated(name: "bytes") { "\"\($0.count)\"" }
        let metadata = await store.metadata(for: asset.id, data: asset.data, eTag: source)
        #expect(metadata.eTag == HTTPETag("\"1\""))
    }

    @Test func cachedResourcesAndNamedContextValues() async throws {
        let store = EmbeddedResourceMetadataStore()
        let tag = HTTPETagSource.generatedFromBody(name: "length") { "\"\($0.count)\"" }
        let asset = EmbeddedHTTPResource(id: "asset", mimeType: "text/plain", eTag: tag, bytes: [65])
        let request = try #require(HTTPRequest(target: "/", method: .GET))
        let initial = await embeddedResource(request: request, resource: asset, metadataStore: store)
        #expect(initial.body?.bytes == [65])
        #expect(initial.headers.first(name: "etag") == "\"1\"")
        let matching = try #require(HTTPRequest(target: "/", method: .GET, headers: ["if-none-match": "\"1\""]))
        let cached = await embeddedResource(request: matching, resource: asset, metadataStore: store)
        #expect(cached.status == .notModified)
        #expect(cached.body == nil)
        let key = RequestContextKey<Int>("first")
        let other = RequestContextKey<Int>("second")
        await request.context.set(7, for: key)
        await request.context.set(9, for: other)
        #expect(await request.context.get(key) == 7)
        #expect(await request.context.get(Int.self) == nil)
        await request.context.remove(key)
        #expect(await request.context.get(key) == nil)
        #expect(await request.context.get(other) == 9)
    }

    @Test func generatedETagDescribesTheBodyActuallyServed() async throws {
        final class Producer: @unchecked Sendable {
            private let lock = NSLock()
            private var count = 0

            func next() -> HTTPBody {
                lock.withLock {
                    count += 1
                    return HTTPBody(bytes: [UInt8(count)])
                }
            }
        }
        let producer = Producer()
        let store = EmbeddedResourceMetadataStore()
        let request = try #require(HTTPRequest(target: "/", method: .GET))
        let source = HTTPETagSource.generatedFromBody(name: "content", cache: false) { body in
            "\"\(body.bytes.first ?? 0)\""
        }
        let asset = EmbeddedHTTPResource(id: "dynamic", mimeType: "application/octet-stream",
                                         eTag: source, body: { producer.next() })
        let first = await embeddedResource(request: request, resource: asset, metadataStore: store)
        #expect(first.body?.bytes == [1])
        #expect(first.headers.first(name: "etag") == "\"1\"")
        let second = await embeddedResource(request: request, resource: asset, metadataStore: store)
        #expect(second.body?.bytes == [2])
        #expect(second.headers.first(name: "etag") == "\"2\"")
    }
}
