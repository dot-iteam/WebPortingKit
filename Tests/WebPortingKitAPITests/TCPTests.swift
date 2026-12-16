import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
import WebPortingKit

@Suite("Portable TCP lifecycle")
struct TCPTests {
    @Test func servesHTTPUsingOnlyPortableTypes() async throws {
        let listener = try TCPListener(host: "127.0.0.1", port: 0)
        defer { listener.close() }
        let server = Task {
            let connection = try await listener.accept()
            try await HTTP1Connection.serve(connection) { request in
                HTTPResponse(body: HTTPBody(string: request.head.uri))
            }
        }
        defer { server.cancel() }
        let url = try #require(URL(string: "http://127.0.0.1:\(listener.port)/portable"))
        let request = URLRequest(url: url, timeoutInterval: 10)
        let (body, response) = try await URLSession.shared.data(for: request)
        #expect((response as? HTTPURLResponse)?.statusCode == 200)
        #expect(body == Data("/portable".utf8))
        try await server.value
    }

    @Test func closingListenerReleasesPendingAccept() async throws {
        let listener = try TCPListener(host: "127.0.0.1", port: 0)
        #expect(listener.port != 0)
        let pending = Task { try await listener.accept() }
        await Task.yield()
        listener.close()
        listener.close()
        await #expect(throws: TCPError.self) { try await pending.value }
    }

    @Test func invalidHostCannotBindPrefix() {
        #expect(throws: TCPError.self) { try TCPListener(host: "127.0.0.1\0invalid", port: 0) }
    }
}
