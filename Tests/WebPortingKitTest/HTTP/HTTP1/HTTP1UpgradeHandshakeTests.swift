import Foundation
import Testing
@testable import WebPortingKit

@Suite("HTTP/1 upgrade handshake validation")
struct HTTP1UpgradeHandshakeTests {
    private var request: HTTPRequestHead {
        .init(method: .GET, uri: "/", headers: ["connection": "keep-alive, Upgrade", "upgrade": "echo, other/1"])
    }

    @Test(arguments: ["", "echo\r\nInjected: yes", "/echo", "echo/", "echo/1/2", "missing"])
    func rejectsInvalidOrUnofferedProtocol(_ name: String) {
        #expect(throws: HTTPConnectionStreamError.self) {
            try HTTP1UpgradeHandshake.encode(.init(protocolName: name) { _ in }, request: request, limits: .init())
        }
    }

    @Test(arguments: ["Connection", "Upgrade", "Content-Length", "Transfer-Encoding", "Trailer", "bad name"])
    func endpointCannotOverrideFraming(_ name: String) {
        #expect(throws: HTTPConnectionStreamError.self) {
            try HTTP1UpgradeHandshake.encode(.init(protocolName: "echo", headers: HTTPHeaders([(name, "x")])) { _ in },
                                             request: request, limits: .init())
        }
    }

    @Test func headerInjectionAndBudget() {
        for value in ["ok\r\nInjected: yes", "\u{7f}", "🙂"] {
            #expect(throws: HTTPConnectionStreamError.self) {
                try HTTP1UpgradeHandshake.encode(.init(protocolName: "echo", headers: ["x-value": value]) { _ in },
                                                 request: request, limits: .init())
            }
        }
        var limits = HTTPServerLimits()
        limits.maximumHeaderBytes = 10
        #expect(throws: HTTPConnectionStreamError.self) {
            try HTTP1UpgradeHandshake.encode(.init(protocolName: "echo") { _ in }, request: request, limits: limits)
        }
    }

    @Test func requiresConnectionUpgradeAndHTTP11() {
        for head in [
            HTTPRequestHead(version: .http1_0, method: .GET, uri: "/", headers: request.headers),
            HTTPRequestHead(method: .HEAD, uri: "/", headers: request.headers),
            HTTPRequestHead(method: .GET, uri: "/", headers: ["upgrade": "echo"]),
            HTTPRequestHead(method: .GET, uri: "/", headers: ["upgrade": "echo", "connection": "Upgrade, close"])
        ] {
            #expect(throws: HTTPConnectionStreamError.self) {
                try HTTP1UpgradeHandshake.encode(.init(protocolName: "echo") { _ in }, request: head, limits: .init())
            }
        }
    }
}
