import Foundation
import Testing
@testable import WebPortingKit

@Suite("Public API edge contracts")
struct APIFunctionCoverageTests {
    @Test func emptyBodiesAndAsynchronousFallback() async throws {
        let url = try #require(URL(string: "/"))
        let empty = HTTPRequest(url: url, method: .GET, headers: [:], body: nil)
        #expect(try await empty.collectBody(upTo: 0).isEmpty)
        #expect(try await empty.receivedTrailers().isEmpty)
        #expect(try await HTTPResponse().collectBody(upTo: 0).isEmpty)
        let request = HTTPRequest(url: url, method: .POST, headers: ["content-type": "application/custom"], body: HTTPBody(string: "custom"))
        let value: String? = try await request.getForm(String.self, upTo: 6, fallback: { bytes, media async throws -> String? in
            await Task.yield()
            #expect(media == "application/custom")
            return String(decoding: bytes, as: UTF8.self)
        })
        #expect(value == "custom")
        await #expect(throws: HTTPBodyStreamError.self) {
            try await request.getForm(String.self, upTo: 5, fallback: { _, _ async -> String? in
                Issue.record("Over-budget input must not reach the decoder")
                return nil
            })
        }
        #expect(HTTPServer<DefaultHTTPRoutingHandler>.defaultMaximumBodySize == 1024 * 1024)
    }

    @Test func statusHashAgreesWithCodeEquality() {
        let statuses: Set<HTTPResponseStatus> = [.ok, .init(statusCode: 200, reasonPhrase: "Different"), .notFound]
        #expect(statuses.count == 2)
        #expect(statuses.contains(.ok))
    }

    @Test func notFoundOverloadsPreserveContent() async throws {
        let request = HTTPRequest(url: try #require(URL(string: "/missing")), method: .GET, headers: [:], body: nil)
        var contextRouter = DefaultHTTPRoutingHandler()
        contextRouter.notFound { (context: inout HTTPContext) async throws in
            context.response.headers.add(name: "x-missing", value: "yes")
        }
        var context = HTTPContext(request: request)
        _ = try await contextRouter.routeWithDecision(context: &context)
        #expect(context.response.status == .notFound)
        #expect(context.response.headers.first(name: "x-missing") == "yes")
        var dataRouter = DefaultHTTPRoutingHandler()
        dataRouter.notFound { (_: HTTPRequest) async throws -> Data in Data("missing".utf8) }
        context = HTTPContext(request: request)
        _ = try await dataRouter.routeWithDecision(context: &context)
        #expect(context.response.status == .notFound)
        #expect(context.response.body?.data == Data("missing".utf8))
    }
}
