import Foundation
import Testing
@testable import WebPortingKit

@Suite("Bounded response write coalescing")
struct ResponseWriteTests {
    @Test(arguments: [false, true])
    func smallResponseUsesOneWrite(_ trailers: Bool) async {
        var app = HTTPApplication()
        app.get { _ in
            var response = HTTPResponse(body: HTTPBody(string: "hello"))
            if trailers { response.trailers = ["server-timing": "yes"] }
            return response
        }
        let wire = NativeWireConnection()
        wire.feed(requestWire())
        await NativeHTTPConnection.serve(wire, exchange: HTTPExchange(app: app, maximumBodySize: 100), limits: .init())
        #expect(wire.sendCount == 1)
        #expect(wire.text.hasPrefix("HTTP/1.1 200"))
        if trailers {
            #expect(wire.text.hasSuffix("5\r\nhello\r\n0\r\nserver-timing: yes\r\n\r\n"))
        } else {
            #expect(wire.text.hasSuffix("\r\n\r\nhello"))
        }
    }

    @Test func largerBodyRetainsBoundedWrites() async {
        var app = HTTPApplication()
        let payload = String(repeating: "x", count: 40_000)
        app.get { _ in HTTPResponse(body: HTTPBody(string: payload)) }
        var limits = HTTPServerLimits()
        limits.maximumResponseChunkBytes = 8192
        let wire = NativeWireConnection()
        wire.feed(requestWire())
        await NativeHTTPConnection.serve(wire, exchange: HTTPExchange(app: app, maximumBodySize: 100), limits: limits)
        #expect(wire.sendCount == 6) // One head plus five bounded body writes.
        #expect(wire.text.hasSuffix(payload))
    }
}
