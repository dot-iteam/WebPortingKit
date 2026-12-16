import Foundation
import Testing
import WebPortingKit

@Suite("Legacy application source compatibility")
struct LegacyCompatibilityTests {
    @Test func trailingClosuresRouteWithoutWrappers() async throws {
        var app = HTTPApplication()
        app.middleware { context in
            context.response.headers.add(name: "x-middleware", value: "kept")
            return .next
        }
        app.get("get-context", maximumBodySize: 8) { context in context.response.body = HTTPBody(string: "ok") }
        app.get("get-response", maximumBodySize: 8) { _ in HTTPResponse(body: HTTPBody(string: "ok")) }
        app.get("get-data", maximumBodySize: 8) { _ in Data("ok".utf8) }
        app.post("post-context", maximumBodySize: 8) { context in context.response.body = HTTPBody(string: "ok") }
        app.post("post-response", maximumBodySize: 8) { _ in HTTPResponse(body: HTTPBody(string: "ok")) }
        app.post("post-data", maximumBodySize: 8) { _ in Data("ok".utf8) }
        app.put("put-context", maximumBodySize: 8) { context in context.response.body = HTTPBody(string: "ok") }
        app.put("put-response", maximumBodySize: 8) { _ in HTTPResponse(body: HTTPBody(string: "ok")) }
        app.put("put-data", maximumBodySize: 8) { _ in Data("ok".utf8) }
        app.delete("delete-context", maximumBodySize: 8) { context in context.response.body = HTTPBody(string: "ok") }
        app.delete("delete-response", maximumBodySize: 8) { _ in HTTPResponse(body: HTTPBody(string: "ok")) }
        app.delete("delete-data", maximumBodySize: 8) { _ in Data("ok".utf8) }
        app.method(method: .PATCH, "method-context", maximumBodySize: 8) { context in context.response.body = HTTPBody(string: "ok") }
        app.method(method: .PATCH, "method-response", maximumBodySize: 8) { _ in HTTPResponse(body: HTTPBody(string: "ok")) }
        app.method(method: .PATCH, "method-data", maximumBodySize: 8) { _ in Data("ok".utf8) }
        app.matchGet("matchGet-context", maximumBodySize: 8) { context in context.response.body = HTTPBody(string: "ok") }
        app.matchGet("matchGet-response", maximumBodySize: 8) { _ in HTTPResponse(body: HTTPBody(string: "ok")) }
        app.matchGet("matchGet-data", maximumBodySize: 8) { _ in Data("ok".utf8) }
        app.matchPost("matchPost-context", maximumBodySize: 8) { context in context.response.body = HTTPBody(string: "ok") }
        app.matchPost("matchPost-response", maximumBodySize: 8) { _ in HTTPResponse(body: HTTPBody(string: "ok")) }
        app.matchPost("matchPost-data", maximumBodySize: 8) { _ in Data("ok".utf8) }
        app.matchPut("matchPut-context", maximumBodySize: 8) { context in context.response.body = HTTPBody(string: "ok") }
        app.matchPut("matchPut-response", maximumBodySize: 8) { _ in HTTPResponse(body: HTTPBody(string: "ok")) }
        app.matchPut("matchPut-data", maximumBodySize: 8) { _ in Data("ok".utf8) }
        app.matchDelete("matchDelete-context", maximumBodySize: 8) { context in context.response.body = HTTPBody(string: "ok") }
        app.matchDelete("matchDelete-response", maximumBodySize: 8) { _ in HTTPResponse(body: HTTPBody(string: "ok")) }
        app.matchDelete("matchDelete-data", maximumBodySize: 8) { _ in Data("ok".utf8) }
        app.matchMethod(method: .PATCH, "matchMethod-context", maximumBodySize: 8) { context in context.response.body = HTTPBody(string: "ok") }
        app.matchMethod(method: .PATCH, "matchMethod-response", maximumBodySize: 8) { _ in HTTPResponse(body: HTTPBody(string: "ok")) }
        app.matchMethod(method: .PATCH, "matchMethod-data", maximumBodySize: 8) { _ in Data("ok".utf8) }
        // The original root registration syntax also compiles with an inferred request.
        app.get { request in HTTPResponse(body: HTTPBody(string: request.method.rawValue)) }
        app.post { _ in Data("POST".utf8) }
        let routes: [(HTTPMethod, String)] = [
            (.GET, "/get-context"),
            (.GET, "/get-response"),
            (.GET, "/get-data"),
            (.POST, "/post-context"),
            (.POST, "/post-response"),
            (.POST, "/post-data"),
            (.PUT, "/put-context"),
            (.PUT, "/put-response"),
            (.PUT, "/put-data"),
            (.DELETE, "/delete-context"),
            (.DELETE, "/delete-response"),
            (.DELETE, "/delete-data"),
            (.PATCH, "/method-context"),
            (.PATCH, "/method-response"),
            (.PATCH, "/method-data"),
            (.GET, "/matchGet-context/child"),
            (.GET, "/matchGet-response/child"),
            (.GET, "/matchGet-data/child"),
            (.POST, "/matchPost-context/child"),
            (.POST, "/matchPost-response/child"),
            (.POST, "/matchPost-data/child"),
            (.PUT, "/matchPut-context/child"),
            (.PUT, "/matchPut-response/child"),
            (.PUT, "/matchPut-data/child"),
            (.DELETE, "/matchDelete-context/child"),
            (.DELETE, "/matchDelete-response/child"),
            (.DELETE, "/matchDelete-data/child"),
            (.PATCH, "/matchMethod-context/child"),
            (.PATCH, "/matchMethod-response/child"),
            (.PATCH, "/matchMethod-data/child")
        ]
        for (method, path) in routes {
            var context = HTTPContext(request: HTTPRequest(url: try #require(URL(string: path)), method: method))
            #expect(try await app.handler.routeWithDecision(context: &context) == .respond)
            #expect(context.response.status == .ok)
            #expect(context.response.body?.data == Data("ok".utf8))
            #expect(context.response.headers.first(name: "x-middleware") == "kept")
            var oversized = HTTPContext(request: HTTPRequest(url: try #require(URL(string: path)), method: method,
                                                               body: HTTPBody(string: "123456789")))
            _ = try await app.handler.routeWithDecision(context: &oversized)
            #expect(oversized.response.status == .payloadTooLarge)
        }
        for method in [HTTPMethod.GET, .POST] {
            var context = HTTPContext(request: HTTPRequest(url: try #require(URL(string: "/")), method: method))
            _ = try await app.handler.routeWithDecision(context: &context)
            #expect(context.response.body?.data == Data(method.rawValue.utf8))
        }
    }

    @Test func cacheAliasHasTheSameType() {
        let original: HTTPCacheValidation = HTTPCacheValidators(eTag: HTTPETag("\"v1\""))
        let current: HTTPCacheValidators = original
        #expect(current.eTag?.rawValue == "\"v1\"")
    }
}
