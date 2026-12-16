import Foundation
import Testing
@testable import WebPortingKit

@Suite("Native HTTP request handling", .timeLimit(.minutes(1)))
struct HTTPChannelRequestTests {
    @Test func middlewareErrorFilter() async {
        var app = HTTPApplication()
        app.errorFilter = HTTPErrorFilter(fallbackMessage: "Please contact support.", allowsDetails: { _ in false })
        app.middleware { _ in throw RouteError.failed }
        app.get { _ in HTTPResponse() }
        let response = await wireResponse(requestWire(), app: app)
        #expect(response.hasPrefix("HTTP/1.1 500"))
        #expect(response.lowercased().contains("content-type: text/plain; charset=utf-8"))
        #expect(response.hasSuffix("Please contact support."))
    }

    @Test func combinesMultipleBodyFramesBeforeRouting() async throws {
        let recorder = BodyRecorder()
        var app = HTTPApplication()
        app.post { request in
            await recorder.record(try await stringBody(from: request))
            return HTTPResponse()
        }
        let connection = NativeWireConnection()
        let exchange = HTTPExchange(app: app, maximumBodySize: 1024)
        let work = Task { await NativeHTTPConnection.serve(connection, exchange: exchange, limits: .init()) }
        connection.feed(requestWire(method: "POST", headers: "Transfer-Encoding: chunked\r\n", body: "3\r\none\r\n3\r\ntwo\r\n"))
        try await Task.sleep(for: .milliseconds(20))
        #expect(await recorder.calls() == 0)
        connection.feed("5\r\nthree\r\n0\r\n\r\n")
        await work.value
        #expect(await recorder.body() == "onetwothree")
        #expect(connection.text.hasPrefix("HTTP/1.1 200"))
    }

    @Test(arguments: [200, 204])
    func emptyResponseFraming(_ code: Int) async {
        var app = HTTPApplication()
        app.get { _ in HTTPResponse(status: .init(statusCode: code)) }
        let response = await wireResponse(requestWire(), app: app)
        #expect(response.hasPrefix("HTTP/1.1 \(code)"))
        #expect(response.lowercased().contains("content-length: 0") == (code == 200))
        #expect(response.hasSuffix("\r\n\r\n"))
    }

    @Test func headResponseOmitsBodyButKeepsContentLength() async {
        var app = HTTPApplication()
        app.method(method: .HEAD, route: HTTPRequestHandlerRouterClosureWrapper { _ in HTTPResponse(body: HTTPBody(string: "BODY")) })
        let response = await wireResponse(requestWire(method: "HEAD"), app: app)
        #expect(response.hasPrefix("HTTP/1.1 200"))
        #expect(response.lowercased().contains("content-length: 4"))
        #expect(response.hasSuffix("\r\n\r\n"))
    }

    @Test func routeErrors() async {
        var app = HTTPApplication()
        app.get { _ -> HTTPResponse in throw RouteError.failed }
        #expect(await wireResponse(requestWire(), app: app).hasPrefix("HTTP/1.1 500"))
    }

    @Test func middlewareDrop() async {
        var app = HTTPApplication()
        app.middleware { _ in .drop }
        app.get { _ in HTTPResponse() }
        #expect(await wireResponse(requestWire(), app: app).isEmpty)
    }

    @Test(arguments: [false, true])
    func rejectsOversizedBodies(_ routeLimit: Bool) async {
        let recorder = BodyRecorder()
        var app = HTTPApplication()
        app.post(maximumBodySize: routeLimit ? 8 : 20) { request in
            await recorder.record(try await stringBody(from: request))
            return HTTPResponse()
        }
        var limits = HTTPServerLimits()
        limits.maximumRequestBodyBytes = routeLimit ? 20 : 8
        let response = await wireResponse(requestWire(method: "POST", headers: "Transfer-Encoding: chunked\r\n", body: "4\r\n1234\r\n5\r\n56789\r\n0\r\n\r\n"), app: app, limits: limits)
        #expect(response.hasPrefix("HTTP/1.1 413"))
        #expect(await recorder.calls() == 0)
    }
}

