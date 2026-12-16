import Testing
@testable import WebPortingKit

@Suite("HTTP server lifecycle")
struct HTTPServerLifecycleTests {
    @Test("stop before start is an idempotent no-op")
    func stopBeforeStart() async {
        let server = HTTPServer(app: HTTPApplication())
        await server.stop()
        await server.stop()
    }

}

