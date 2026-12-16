import Foundation
import Testing
@testable import WebPortingKit

struct RoutingOverloadTests {
    struct Registration: Sendable {
        let name: String
        let method: HTTPMethod
        let prefix: Bool
        let register: @Sendable (inout HTTPApplication<DefaultHTTPRoutingHandler>) -> Void
    }
    private static let contextRoute: HTTPRequestHandlerClosure = { context in
        context.response.body = HTTPBody(string: "route")
    }
    private static let responseRoute: HTTPRequestHandlerRouterClosure = { _ in
        HTTPResponse(body: HTTPBody(string: "route"))
    }
    private static let dataRoute: HTTPRequestHandlerDataRouteClosure = { _ in Data("route".utf8) }
    static let registrations: [Registration] = [
        Registration(name: "get-context", method: .GET, prefix: false, register: { $0.get("api", maximumBodySize: 2, route: contextRoute) }),
        Registration(name: "get-response", method: .GET, prefix: false, register: { $0.get("api", maximumBodySize: 2, route: responseRoute) }),
        Registration(name: "get-data", method: .GET, prefix: false, register: { $0.get("api", maximumBodySize: 2, route: dataRoute) }),
        Registration(name: "get-handler", method: .GET, prefix: false, register: { $0.get("api", maximumBodySize: 2, route: HTTPRequestHandlerClosureWrapper(closure: contextRoute)) }),
        Registration(name: "matchGet-context", method: .GET, prefix: true, register: { $0.matchGet("api", maximumBodySize: 2, route: contextRoute) }),
        Registration(name: "matchGet-response", method: .GET, prefix: true, register: { $0.matchGet("api", maximumBodySize: 2, route: responseRoute) }),
        Registration(name: "matchGet-data", method: .GET, prefix: true, register: { $0.matchGet("api", maximumBodySize: 2, route: dataRoute) }),
        Registration(name: "matchGet-handler", method: .GET, prefix: true, register: { $0.matchGet("api", maximumBodySize: 2, route: HTTPRequestHandlerClosureWrapper(closure: contextRoute)) }),
        Registration(name: "post-context", method: .POST, prefix: false, register: { $0.post("api", maximumBodySize: 2, route: contextRoute) }),
        Registration(name: "post-response", method: .POST, prefix: false, register: { $0.post("api", maximumBodySize: 2, route: responseRoute) }),
        Registration(name: "post-data", method: .POST, prefix: false, register: { $0.post("api", maximumBodySize: 2, route: dataRoute) }),
        Registration(name: "post-handler", method: .POST, prefix: false, register: { $0.post("api", maximumBodySize: 2, route: HTTPRequestHandlerClosureWrapper(closure: contextRoute)) }),
        Registration(name: "matchPost-context", method: .POST, prefix: true, register: { $0.matchPost("api", maximumBodySize: 2, route: contextRoute) }),
        Registration(name: "matchPost-response", method: .POST, prefix: true, register: { $0.matchPost("api", maximumBodySize: 2, route: responseRoute) }),
        Registration(name: "matchPost-data", method: .POST, prefix: true, register: { $0.matchPost("api", maximumBodySize: 2, route: dataRoute) }),
        Registration(name: "matchPost-handler", method: .POST, prefix: true, register: { $0.matchPost("api", maximumBodySize: 2, route: HTTPRequestHandlerClosureWrapper(closure: contextRoute)) }),
        Registration(name: "put-context", method: .PUT, prefix: false, register: { $0.put("api", maximumBodySize: 2, route: contextRoute) }),
        Registration(name: "put-response", method: .PUT, prefix: false, register: { $0.put("api", maximumBodySize: 2, route: responseRoute) }),
        Registration(name: "put-data", method: .PUT, prefix: false, register: { $0.put("api", maximumBodySize: 2, route: dataRoute) }),
        Registration(name: "put-handler", method: .PUT, prefix: false, register: { $0.put("api", maximumBodySize: 2, route: HTTPRequestHandlerClosureWrapper(closure: contextRoute)) }),
        Registration(name: "matchPut-context", method: .PUT, prefix: true, register: { $0.matchPut("api", maximumBodySize: 2, route: contextRoute) }),
        Registration(name: "matchPut-response", method: .PUT, prefix: true, register: { $0.matchPut("api", maximumBodySize: 2, route: responseRoute) }),
        Registration(name: "matchPut-data", method: .PUT, prefix: true, register: { $0.matchPut("api", maximumBodySize: 2, route: dataRoute) }),
        Registration(name: "matchPut-handler", method: .PUT, prefix: true, register: { $0.matchPut("api", maximumBodySize: 2, route: HTTPRequestHandlerClosureWrapper(closure: contextRoute)) }),
        Registration(name: "delete-context", method: .DELETE, prefix: false, register: { $0.delete("api", maximumBodySize: 2, route: contextRoute) }),
        Registration(name: "delete-response", method: .DELETE, prefix: false, register: { $0.delete("api", maximumBodySize: 2, route: responseRoute) }),
        Registration(name: "delete-data", method: .DELETE, prefix: false, register: { $0.delete("api", maximumBodySize: 2, route: dataRoute) }),
        Registration(name: "delete-handler", method: .DELETE, prefix: false, register: { $0.delete("api", maximumBodySize: 2, route: HTTPRequestHandlerClosureWrapper(closure: contextRoute)) }),
        Registration(name: "matchDelete-context", method: .DELETE, prefix: true, register: { $0.matchDelete("api", maximumBodySize: 2, route: contextRoute) }),
        Registration(name: "matchDelete-response", method: .DELETE, prefix: true, register: { $0.matchDelete("api", maximumBodySize: 2, route: responseRoute) }),
        Registration(name: "matchDelete-data", method: .DELETE, prefix: true, register: { $0.matchDelete("api", maximumBodySize: 2, route: dataRoute) }),
        Registration(name: "matchDelete-handler", method: .DELETE, prefix: true, register: { $0.matchDelete("api", maximumBodySize: 2, route: HTTPRequestHandlerClosureWrapper(closure: contextRoute)) }),
    ]

    @Test("registration overloads retain method, path, body limit and middleware", arguments: registrations)
    func registration(_ test: Registration) async throws {
        var app = HTTPApplication()
        app.middleware { context in
            context.response.headers.add(name: "x-middleware", value: "present")
            return .next
        }
        test.register(&app)
        let target = test.prefix ? "/API/child" : "/API"
        func context(_ path: String, method: HTTPMethod, body: HTTPBody? = nil) throws -> HTTPContext {
            HTTPContext(request: HTTPRequest(url: try #require(URL(string: path)), method: method, headers: [:], body: body, trailers: nil, cookies: [:]))
        }
        var matched = try context(target, method: test.method)
        _ = try await app.handler.routeWithDecision(context: &matched)
        #expect(matched.response.status == .ok)
        #expect(matched.response.body?.getString(at: 0, length: 5) == "route")
        #expect(matched.response.headers.first(name: "x-middleware") == "present")
        var wrongMethod = try context(target, method: .PATCH)
        _ = try await app.handler.routeWithDecision(context: &wrongMethod)
        #expect(wrongMethod.response.status == .notFound)
        var wrongPath = try context("/apiculture", method: test.method)
        _ = try await app.handler.routeWithDecision(context: &wrongPath)
        #expect(wrongPath.response.status == .notFound)
        var oversized = try context(target, method: test.method, body: HTTPBody(string: "123"))
        _ = try await app.handler.routeWithDecision(context: &oversized)
        #expect(oversized.response.status == .payloadTooLarge)
        #expect(oversized.response.body == nil)
    }
}
