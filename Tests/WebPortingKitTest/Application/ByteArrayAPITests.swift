import Foundation
import Testing
import WebPortingKit

@Suite("Byte array application APIs")
struct ByteArrayAPITests {
    @Test func routeArraysLikeData() async throws {
        var app = HTTPApplication()
        app.get("raw") { _ in [0, 255, 10] }
        app.post("raw") { _ in [0, 255, 10] }
        app.put("raw") { _ in [0, 255, 10] }
        app.delete("raw") { _ in [0, 255, 10] }
        app.method(method: .PATCH, "raw") { _ in [0, 255, 10] }
        app.matchGet("prefix") { _ in [0, 255, 10] }
        app.matchPost("prefix") { _ in [0, 255, 10] }
        app.matchPut("prefix") { _ in [0, 255, 10] }
        app.matchDelete("prefix") { _ in [0, 255, 10] }
        app.matchMethod(method: .PATCH, "prefix") { _ in [0, 255, 10] }
        app.notFound { _ in [0, 255, 10] }

        app.endpoint("/endpoint", method: .POST, maximumBodySize: 8) { request in
            try await request.collectBytes(upTo: 8)
        }
        let head = HTTPRequestHead(method: .POST, uri: "/endpoint")
        #expect(app.handler.maximumBodySize(for: head) == 8)
        let endpointRequest = try #require(HTTPRequest(target: "/endpoint", method: .POST, bytes: [255]))
        var endpoint = HTTPContext(request: endpointRequest)
        _ = try await app.handler.routeWithDecision(context: &endpoint)
        #expect(endpoint.response.bytes == [255])
        #expect(endpoint.response.headers.first(name: "content-type") == "application/octet-stream")

        for method in [HTTPMethod.GET, .POST, .PUT, .DELETE, .PATCH] {
            for target in ["/raw", "/prefix/child", "/missing"] {
                let request = try #require(HTTPRequest(target: target, method: method))
                var context = HTTPContext(request: request)
                context.response.headers.add(name: "x-middleware", value: "preserved")
                _ = try await app.handler.routeWithDecision(context: &context)
                #expect(context.response.status == (target == "/missing" ? .notFound : .ok))
                #expect(context.response.headers.first(name: "content-type") == "application/octet-stream")
                #expect(context.response.headers.first(name: "x-middleware") == "preserved")
                #expect(context.response.bytes == [0, 255, 10])
            }
        }
    }

    @Test func conversionsAndLimits() async throws {
        let bytes: [UInt8] = [0, 255]
        #expect(bytes.http().bytes == bytes)
        #expect(bytes.http(type: .txt).headers.first(name: "content-type") == HTTPMimeType.txt.contentType)
        #expect(httpContent(type: .bin, bytes: { [] }).bytes == [])
        #expect(httpContent(type: "application/octet-stream", bytes: { nil }).bytes == nil)
        var response = HTTPResponse(status: .created, bytes: bytes)
        #expect(try await response.collectBytes(upTo: 2) == bytes)
        await #expect(throws: HTTPBodyStreamError.limitExceeded) { try await response.collectBytes(upTo: 1) }
        response.bytes = nil
        #expect(response.bytes == nil)
        response.bytes = []
        #expect(response.bytes == [])

        let request = try #require(HTTPRequest(target: "/", method: .POST, headers: ["Content-Type": "application/custom"],
                                                 bytes: bytes))
        #expect(request.bytes == bytes)
        let count = try await request.decodeBytes(upTo: 2) { collected, mediaType in
            #expect(mediaType == "application/custom")
            return collected.count
        }
        #expect(count == 2)
        let form = try await request.getForm(Int.self, upTo: 2, bytesFallback: { (value, _) throws -> Int? in
            value.count
        })
        #expect(form == 2)
        let asyncForm = try await request.getForm(Int.self, upTo: 2, bytesFallback: { (value, _) async throws -> Int? in
            value.count
        })
        #expect(asyncForm == 2)
    }

    @Test func resourceAndMultipartByteAdapters() async throws {
        let raw = Array("--boundary--".utf8)
        let parser = try #require(MultipartFormStream(bytes: raw, contentType: "multipart/form-data; boundary=boundary"))
        #expect(parser.bytes == raw)
        var part = MultipartFile(headers: [:], bytes: [255])
        #expect(part.bytes == [255])
        part.bytes = []
        #expect(part.bytes == [])
        part.bytes = nil
        #expect(part.bytes == nil)

        let store = EmbeddedResourceMetadataStore()
        let content: @Sendable () -> [UInt8] = { [0, 255] }
        let eTag = HTTPETagSource.generatedFromBytes(name: "length") { "\"\($0.count)\"" }
        let asset = EmbeddedHTTPResource(id: "demo", mimeType: "application/octet-stream", eTag: eTag, bytes: content)
        #expect(asset.bytes() == [0, 255])
        #expect(eTag.eTag(for: asset.bytes()) == HTTPETag("\"2\""))
        let generation = HTTPETagGeneration(name: "length", byteGenerator: { HTTPETag("\"\($0.count)\"") })
        #expect(generation.eTag(for: asset.bytes()) == HTTPETag("\"2\""))
        #expect(await store.metadata(for: "demo", bytes: asset.bytes, eTag: eTag).eTag == HTTPETag("\"2\""))
        let request = try #require(HTTPRequest(target: "/", method: .GET))
        let response = await embeddedResource(request: request, id: "demo", mimeType: asset.mimeType,
                                              bytes: asset.bytes, metadataStore: store, eTag: eTag)
        #expect(response.bytes == [0, 255])
        #expect(response.headers.first(name: "etag") == "\"2\"")

        if case .data(let pem) = SecureServerIdentity.bytes([0, 255]) {
            #expect(Array(pem) == [0, 255])
        } else {
            Issue.record("Expected an in-memory identity")
        }
    }
}
