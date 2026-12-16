import Foundation
import Testing
@testable import WebPortingKit

@Suite("Transport boundary")
struct TransportBoundaryTests {
    actor RecordingTransport: HTTPServerTransport {
        var address: String?
        var stops = 0
        func start(host: String, port: Int) async throws { address = "\(host):\(port)" }
        func stop() async { stops += 1 }
    }

    @Test func serverDelegatesThroughBoundary() async throws {
        let backend = RecordingTransport()
        let server = HTTPServer<DefaultHTTPRoutingHandler>(transport: backend)
        try await server.start(host: "localhost", port: 1234)
        await server.stop()
        #expect(await backend.address == "localhost:1234")
        #expect(await backend.stops == 1)
    }

    @Test func ownedBytesAndMetadataPreserveValues() throws {
        var data = Data([99, 0, 255, 1])
        let body = HTTPBody(data: Data(data.dropFirst()))
        data.removeAll()
        #expect(body.getBytes(at: 0, length: 3) == [0, 255, 1])
        var decoder = try HTTP1RequestDecoder()
        var cursor = 0
        let event = try decoder.next(in: Data("CUSTOM /x?q=1 HTTP/1.0\r\nX-Key: 1\r\nx-key: 2\r\n\r\n".utf8), cursor: &cursor)
        guard case .head(let head, _) = event else { Issue.record("Expected request head"); return }
        #expect(head.method.rawValue == "CUSTOM")
        #expect(head.version == .http1_0)
        #expect(head.headers["X-KEY"] == ["1", "2"])
        #expect(head.uri == "/x?q=1")
        #expect(head.headers.map(\.name) == ["X-Key", "x-key"])
    }

    @Test func sharedExchangeHandlesHeadErrorsLimitsAndDrop() async throws {
        var app = HTTPApplication()
        app.get { _ in HTTPResponse(body: HTTPBody(string: "hello")) }
        app.handler.method(method: .HEAD, path: [], route: { _ -> HTTPResponse in HTTPResponse(body: HTTPBody(string: "hello")) })
        let exchange = HTTPExchange(app: app, maximumBodySize: 3)
        let response = try #require(await exchange.respond(to: .init(method: .HEAD, uri: "/"), body: nil, trailers: nil))
        #expect(response.body == nil)
        #expect(response.headers.first(name: "content-length") == "5")
        let oversized = await exchange.respond(to: .init(method: .POST, uri: "/"), body: HTTPBody(string: "1234"), trailers: nil)
        #expect(oversized?.status == .payloadTooLarge)

        app.middleware { _ in throw RouteError.failed }
        app.errorFilter = HTTPErrorFilter(allowsDetails: { _ in false })
        let errors = HTTPExchange(app: app, maximumBodySize: 3)
        let failure = await errors.respond(to: .init(method: .GET, uri: "/"), body: nil, trailers: nil)
        #expect(failure?.status == .internalServerError)
        #expect(failure?.body?.isEmpty == false)

        var dropping = HTTPApplication()
        dropping.middleware { _ in .drop }
        #expect(await HTTPExchange(app: dropping, maximumBodySize: 3)
            .respond(to: .init(method: .GET, uri: "/"), body: nil, trailers: nil) == nil)
    }

    @Test("Invalid status codes never reach the wire encoder", arguments: [-1, 0, 99, 600, Int.max])
    func invalidStatus(_ code: Int) {
        var response = HTTPResponse(status: .init(statusCode: code))
        prepareHTTPResponse(&response, method: .GET, version: .http1_1)
        #expect(response.status == .internalServerError)
    }
}
