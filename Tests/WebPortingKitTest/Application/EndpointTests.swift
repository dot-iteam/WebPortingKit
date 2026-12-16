import Foundation
import Testing
@testable import WebPortingKit

private actor EndpointCalls {
    var count = 0
    func hit() { count += 1 }
}

@Suite("Application HTTP and connection endpoints", .timeLimit(.minutes(1)))
struct EndpointTests {
    private func upgradeRequest(path: String = "/live", extra: String = "", bytes: String = "") -> String {
        "GET \(path) HTTP/1.1\r\nHost: localhost\r\nConnection: Upgrade\r\nUpgrade: echo\r\n\(extra)\r\n\(bytes)"
    }

    @Test(arguments: ["GET", "POST", "PATCH", "CUSTOM"])
    func anyMethodAndSpecificPrecedence(_ method: String) async {
        var app = HTTPApplication()
        app.endpoint("/nested/path") { _ in HTTPResponse(status: .accepted) }
        app.endpoint("/nested/path", method: .POST) { _ in HTTPResponse(status: .noContent) }
        let response = await wireResponse(requestWire(method: method, path: "/nested/path"), app: app)
        #expect(response.hasPrefix(method == "POST" ? "HTTP/1.1 204" : "HTTP/1.1 202"))
    }

    @Test func handoffPreservesBufferedBytesAndClosesOnReturn() async {
        var app = HTTPApplication()
        app.connectionEndpoint("/live") { _ in
            HTTPConnectionUpgrade(protocolName: "echo") { stream in
                let data = try #require(await stream.read(maximumBytes: 3))
                #expect(data.data == Data("abc".utf8))
                try await stream.write(data)
            }
        }
        let result = await wireResponse(upgradeRequest(bytes: "abc"), app: app)
        #expect(result.hasPrefix("HTTP/1.1 101 Switching Protocols\r\n"))
        #expect(result.contains("Upgrade: echo\r\n"))
        #expect(result.hasSuffix("\r\n\r\nabc"))
        #expect(!result.lowercased().contains("content-length"))
        #expect(!result.lowercased().contains("transfer-encoding"))
    }

    @Test func combinedEndpointCanDeclineUpgrade() async {
        var app = HTTPApplication()
        app.endpoint("/live") { request -> HTTPEndpointResult in
            if request.headers.contains(name: "x-accept") {
                return .connection(HTTPConnectionUpgrade(protocolName: "echo") { stream in
                    try await stream.write(HTTPBody(data: Data("ready".utf8)))
                })
            }
            return .response(HTTPResponse(status: .forbidden))
        }
        let denied = await wireResponse(requestWire(path: "/live", headers: "Upgrade: echo\r\n"), app: app)
        #expect(denied.hasPrefix("HTTP/1.1 403"))
        let accepted = await wireResponse(upgradeRequest(extra: "X-Accept: yes\r\n"), app: app)
        #expect(accepted.hasPrefix("HTTP/1.1 101"))
        #expect(accepted.hasSuffix("ready"))
    }

    @Test func middlewarePreventsConnectionHandler() async {
        let calls = EndpointCalls()
        var app = HTTPApplication()
        app.middleware { context in
            context.response = HTTPResponse(status: .forbidden)
            return .respond
        }
        app.connectionEndpoint("/live") { _ in
            await calls.hit()
            return HTTPConnectionUpgrade(protocolName: "echo") { _ in await calls.hit() }
        }
        let result = await wireResponse(requestWire(path: "/live", headers: "Upgrade: echo\r\n"), app: app)
        #expect(result.hasPrefix("HTTP/1.1 403"))
        #expect(await calls.count == 0)
    }

    @Test func incompleteRequestCannotBecomeLiveConnection() async {
        let calls = EndpointCalls()
        var app = HTTPApplication()
        app.connectionEndpoint("/live") { _ in
            HTTPConnectionUpgrade(protocolName: "echo") { _ in await calls.hit() }
        }
        let result = await wireResponse(upgradeRequest(extra: "Content-Length: 3\r\n", bytes: "abc"), app: app)
        #expect(result.hasPrefix("HTTP/1.1 400"))
        #expect(await calls.count == 0)
    }

    @Test func consumedRequestBodyThenBufferedProtocolBytes() async {
        var app = HTTPApplication()
        app.connectionEndpoint("/live") { request in
            let body = try await request.collectBody(upTo: 3)
            #expect(body.data == Data("abc".utf8))
            return HTTPConnectionUpgrade(protocolName: "echo") { stream in
                let bytes = try #require(await stream.read())
                #expect(bytes.data == Data("xyz".utf8))
                try await stream.write(bytes)
            }
        }
        let result = await wireResponse(upgradeRequest(extra: "Content-Length: 3\r\n", bytes: "abcxyz"), app: app)
        #expect(result.hasPrefix("HTTP/1.1 101"))
        #expect(result.hasSuffix("xyz"))
    }

    @Test func http2CannotHandOverSharedSocket() async {
        let calls = EndpointCalls()
        var app = HTTPApplication()
        app.connectionEndpoint("/live") { _ in
            HTTPConnectionUpgrade(protocolName: "echo") { _ in await calls.hit() }
        }
        let result = await HTTPExchange(app: app, maximumBodySize: 100).respond(
            to: HTTPRequestHead(version: .http2, method: .GET, uri: "/live"), body: nil, trailers: nil)
        #expect(result?.status == .notImplemented)
        #expect(result?.connectionUpgrade == nil)
        #expect(await calls.count == 0)
    }

    @Test func liveFailureDoesNotAppendHTTPError() async {
        var app = HTTPApplication()
        app.connectionEndpoint("/live") { _ in
            HTTPConnectionUpgrade(protocolName: "echo") { stream in
                try await stream.write(HTTPBody(data: Data("started".utf8)))
                throw HTTPConnectionStreamError.closed
            }
        }
        let result = await wireResponse(upgradeRequest(), app: app)
        #expect(result.hasPrefix("HTTP/1.1 101"))
        #expect(result.hasSuffix("started"))
        #expect(result.components(separatedBy: "HTTP/1.1").count == 2)
    }
}
