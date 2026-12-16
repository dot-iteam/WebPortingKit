import Foundation
import Testing
@testable import WebPortingKit

struct PublicBoundaryTests {
    private func context(_ path: String = "/missing", method: HTTPMethod = .GET) throws -> HTTPContext {
        HTTPContext(request: HTTPRequest(url: try #require(URL(string: path)), method: method, headers: [:], body: nil, trailers: nil, cookies: [:]))
    }

    @Test func contextRemoval() async {
        let context = RequestContext()
        await context.set("value")
        await context.remove(String.self)
        #expect(await context.get(String.self) == nil)
    }

    @Test func publicParsingAndHeaderFactories() {
        #expect(parseFormURLValues("a=1&a=2&plus=a+b") == ["a": ["1", "2"], "plus": ["a b"]])
        #expect(parseFormURLValues("a=%") == [:])
        #expect(FormDataIndexKey(stringValue: "not-an-index") == nil)
        let tag = HTTPETag(rawValue: "\"version\"")
        #expect(tag == HTTPETag.from(value: "\"version\""))
        let date = HTTPLastModified.from(date: Date(timeIntervalSince1970: 42.9))
        #expect(date.date == Date(timeIntervalSince1970: 42))
        let validators = HTTPCacheValidators.from(lastModified: date, eTag: tag)
        #expect(validators.eTag == tag && validators.lastModified == date)
        var headers = HTTPHeaders()
        headers.add(cookie: ResponseCookie(name: "name", value: "value", options: [.httpOnly, .secure]))
        #expect(headers.first(name: "set-cookie") == "name=value; HttpOnly; Secure")
        #expect(CookieOption.path("bad\r\nvalue").appendString == "")
    }

    @Test func mimeHelpersAndEmbeddedBytes() async throws {
        let registry = HTTPMimeTypeRegistry(["txt": "text/custom"])
        #expect(HTTPMimeType.txt.contentType(registry: registry) == "text/custom")
        #expect(HTTPMimeType.pdf.contentType(registry: registry, default: "fallback") == "fallback")
        #expect(Data("hello".utf8).http(type: .txt).headers.first(name: "content-type") == HTTPMimeType.txt.contentType)
        #expect(httpContent(type: .json) { Data("{}".utf8) }.headers.first(name: "content-type") == HTTPMimeType.json.contentType)
        let resource = EmbeddedHTTPResource(id: UUID(), mimeType: "application/octet-stream", bytes: [0, 255])
        let response = await embeddedResource(request: try context().request, resource: resource)
        #expect(response.body?.getBytes(at: 0, length: 2) == [0, 255])
        #expect(MultipartFile(headers: [:], data: Data([255])).description == "")
    }

    @Test func multipartDecoderArrayDispatch() throws {
        let part = MultipartFile(headers: ["content-disposition": "form-data; name=\"value\""], data: Data("42".utf8))
        let decoder = MultipartFormDecoder(storage: .parts([part]), codingPath: [], userInfo: [:])
        var container = try decoder.unkeyedContainer()
        #expect(try container.decode(Int.self) == 42)
        #expect(throws: DecodingError.self) { try MultipartFormDecoder(parts: [part]).unkeyedContainer() }
    }

    @Test("not-found adapters retain custom bodies", arguments: [0, 1, 2])
    func notFoundAdapters(_ variant: Int) async throws {
        var app = HTTPApplication()
        let route: HTTPRequestHandlerClosure = { $0.response.body = HTTPBody(string: "missing") }
        switch variant {
        case 0: app.notFound(HTTPRequestHandlerClosureWrapper(closure: route))
        case 1: app.notFound(route)
        default: app.notFound { _ -> Data in Data("missing".utf8) }
        }
        var state = try context()
        _ = try await app.handler.routeWithDecision(context: &state)
        #expect(state.response.status == .notFound)
        #expect(state.response.body?.getString(at: 0, length: 7) == "missing")
    }

    @Test func middlewareAndCustomPrefixMethod() async throws {
        var app = HTTPApplication()
        app.middleware(HTTPMiddlewareClosureWrapper { state in
            state.response.headers.add(name: "x-middleware", value: "yes")
            return .next
        })
        app.matchMethod(method: .PATCH, "api", route: HTTPRequestHandlerClosureWrapper { state in
            state.response.status = .accepted
        })
        var state = try context("/api/child", method: .PATCH)
        _ = try await app.handler.routeWithDecision(context: &state)
        #expect(state.response.status == .accepted)
        #expect(state.response.headers.first(name: "x-middleware") == "yes")
    }

    @Test func stringRootFileOverloads() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try Data("file".utf8).write(to: root.appendingPathComponent("a.txt"))
        let req = try context("/assets/a.txt").request
        let direct = await staticFile(request: req, from: root.path, pathPrefix: ["assets"])
        #expect(try await direct.collectBody(upTo: 4).getString(at: 0, length: 4) == "file")
        var app = HTTPApplication()
        app.staticFiles("assets", location: root.path)
        var state = HTTPContext(request: req)
        _ = try await app.handler.routeWithDecision(context: &state)
        #expect(try await state.response.collectBody(upTo: 4).getString(at: 0, length: 4) == "file")
    }
}
