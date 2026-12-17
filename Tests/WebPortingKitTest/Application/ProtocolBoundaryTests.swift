import Foundation
import Testing
@testable import WebPortingKit

@Suite("Application protocol boundaries")
struct ProtocolBoundaryTests {
    @Test func customRouterUsesTheServerBodyLimitByDefault() {
        struct Router: HTTPRoutingHandler {
            func routeWithDecision(context: inout HTTPContext) async throws -> HTTPRoutingDecision {
                .respond
            }
        }
        let exchange = HTTPExchange(app: HTTPApplication(handler: Router()), maximumBodySize: 128)
        #expect(exchange.bodyLimit(for: HTTPRequestHead(method: .POST, uri: "/")) == 128)
    }

    @Test func routingPolicyAndLimitsDecodeTheSamePath() async throws {
        let target = "//Us%65rs/a%2Fb%3Fc+%2B?q=ignored"
        let head = HTTPRequestHead(method: .GET, uri: target)
        var policy = HTTPTransportPolicy()
        try policy.endpoint("/users/a%2Fb%3Fc++", policy: .allowHTTP)
        #expect(policy.policy(for: head) == .allowHTTP)
        var app = HTTPApplication()
        app.get("users", "a/b?c++", maximumBodySize: 2) { request in
            #expect(request.path == ["/", "Users", "a/b?c++"])
            return HTTPResponse(status: .accepted)
        }
        let exchange = HTTPExchange(app: app, maximumBodySize: 100)
        #expect(exchange.bodyLimit(for: head) == 2)
        let response = await exchange.respond(to: head, body: nil, trailers: nil)
        #expect(response?.status == .accepted)
        #expect(requestPath("/%252F") == ["/", "%2F"])
        #expect(requestPath("/%EF%BB%BFa") == ["/", "\u{feff}a"])
    }

    @Test func malformedUTF8NeverSelectsAnApplicationRoute() async throws {
        let invalid = HTTPRequestHead(method: .GET, uri: "/%FF")
        var policy = HTTPTransportPolicy(defaultPolicy: .allowHTTP)
        #expect(throws: HTTPServerError.invalidConfiguration) {
            try policy.endpoint("/%FF", policy: .allowHTTP)
        }
        #expect(policy.policy(for: invalid) == .httpsOnly)
        var app = HTTPApplication()
        app.middleware { _ in
            Issue.record("Middleware ran on an undecodable path")
            return .next
        }
        let exchange = HTTPExchange(app: app, maximumBodySize: 100)
        let response = await exchange.respond(to: invalid, body: nil, trailers: nil)
        #expect(response?.status == .badRequest)
    }

    @Test func requestURLPreservesEscapesAndTargetForms() throws {
        for target in ["/", "/a%2Fb?q=%23", "//a%2Fb?q=%23", "///a/b?", "//user@example/path"] {
            let url = try #require(httpRequestURL(target))
            let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
            let parts = target.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
            #expect(components.percentEncodedPath == String(parts[0]))
            #expect(components.percentEncodedQuery == (parts.count == 2 ? String(parts[1]) : nil))
            #expect(url.host == nil || url.host == "")
            #expect(url.user == nil)
        }
        #expect(httpRequestURL("https://example.com/a?q=1")?.host == "example.com")
        #expect(httpRequestURL("*")?.relativeString == "*")
    }

    @Test(arguments: [HTTPVersion.http1_1, .http2])
    func invalidFinalResponseTerminatesStream(_ version: HTTPVersion) async throws {
        let observation = BodyCancellationTests.Observation()
        let stream = try HTTPBodyStream(maximumChunkSize: 16, next: { _ in
            Issue.record("Invalid final response must not read its producer")
            return nil
        }, onTermination: { await observation.terminate() })
        var app = HTTPApplication()
        app.get { _ in HTTPResponse(status: .init(statusCode: 103), stream: stream) }
        let response = await HTTPExchange(app: app, maximumBodySize: 100).respond(
            to: .init(version: version, method: .GET, uri: "/"), body: nil, trailers: nil)
        #expect(response?.status == .internalServerError)
        #expect(response?.bodyStream == nil)
        #expect(await observation.terminations == 1)
    }

    @Test(arguments: [HTTPVersion.http1_0, .http1_1, .http2])
    func informationalStatusCannotBeFinal(_ version: HTTPVersion) {
        for code in 100..<200 {
            var response = HTTPResponse(status: .init(statusCode: code), body: HTTPBody(string: "invalid"))
            prepareHTTPResponse(&response, method: .GET, version: version)
            #expect(response.status == .internalServerError)
            #expect(response.body == nil)
            #expect(response.headers.first(name: "content-length") == "0")
        }
    }

    @Test(arguments: ["/admin/secret?q=%2F", "//admin/secret?q=%2F", "///admin/secret?q=%2F"])
    func leadingSlashesPreserveRouteAndLimit(_ target: String) async throws {
        var app = HTTPApplication()
        app.handler.method(method: .GET, path: ["admin", "secret"], maximumBodySize: 2) { request -> HTTPResponse in
            #expect(request.url.host == nil || request.url.host == "")
            #expect(request.url.query == "q=%2F")
            return HTTPResponse(body: HTTPBody(string: "intended"))
        }
        app.get("secret") { _ in HTTPResponse(body: HTTPBody(string: "wrong")) }
        let exchange = HTTPExchange(app: app, maximumBodySize: 100)
        let head = HTTPRequestHead(method: .GET, uri: target)
        #expect(exchange.bodyLimit(for: head) == 2)
        let response = try #require(await exchange.respond(to: head, body: nil, trailers: nil))
        #expect(response.body == HTTPBody(string: "intended"))
        let rejected = await exchange.respond(to: head, body: HTTPBody(string: "123"), trailers: nil)
        #expect(rejected?.status == .payloadTooLarge)
    }
}
