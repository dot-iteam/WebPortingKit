import Testing
@testable import WebPortingKit

@Suite("Actor-owned server lifecycle")
struct ServerLifecycleFoundationTests {
    actor BindGate {
        var entered = false
        private var continuation: CheckedContinuation<Void, Never>?
        private var released = false
        func wait() async {
            entered = true
            if released { return }
            await withCheckedContinuation { continuation = $0 }
        }
        func release() {
            released = true
            continuation?.resume()
            continuation = nil
        }
    }

    @Test func stopDuringBindClosesLateListenerAndAllowsRestart() async throws {
        let gate = BindGate()
        let backend = NativeHTTPServerBackend(app: HTTPApplication(), listenerFactory: { GatedNativeListener(base: try makeNativeListener(), gate: gate) })
        let run = Task { try await backend.start(host: "127.0.0.1", port: 0) }
        for _ in 0..<200 {
            if await gate.entered { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(await gate.entered)
        await #expect(throws: HTTPServerError.self) { try await backend.start(host: "127.0.0.1", port: 0) }
        let stop = Task { await backend.stop() }
        for _ in 0..<200 {
            if await backend.isStopping { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(await backend.isStopping)
        await gate.release()
        await stop.value
        try await run.value
        #expect(await backend.boundPort == nil)
        let restart = Task { try await backend.start(host: "127.0.0.1", port: 0) }
        for _ in 0..<200 {
            if await backend.boundPort != nil { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(await backend.boundPort != nil)
        await backend.stop()
        try await restart.value
        #expect(await backend.boundPort == nil)
    }

    @Test func cancellingStartClosesItsRun() async throws {
        let backend = NativeHTTPServerBackend(app: HTTPApplication())
        let task = Task { try await backend.start(host: "127.0.0.1", port: 0) }
        for _ in 0..<200 {
            if await backend.boundPort != nil { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(await backend.boundPort != nil)
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(await backend.boundPort == nil)
        await backend.stop()
    }

    @Test func invalidAdmissionFailsBeforeBinding() async {
        var limits = HTTPServerLimits()
        limits.maximumConnections = 0
        let server = HTTPServer(app: HTTPApplication(), limits: limits)
        await #expect(throws: HTTPServerError.invalidConfiguration) {
            try await server.start(host: "127.0.0.1", port: 0)
        }
    }

    @Test func invalidLimitsFailBeforeBinding() async {
        var limits = HTTPServerLimits()
        limits.maximumQueuedBodyBytes = 0
        let backend = NativeHTTPServerBackend(app: HTTPApplication(), limits: limits)
        await #expect(throws: HTTPServerError.self) { try await backend.start(host: "127.0.0.1", port: 0) }
        #expect(await backend.boundPort == nil)
    }
}

private struct GatedNativeListener: NativeListener {
    let base: any NativeListener
    let gate: ServerLifecycleFoundationTests.BindGate
    func start(host: String, port: Int, accept: @escaping @Sendable (any NativeConnection) -> Void,
               failed: @escaping @Sendable (any Error) -> Void) async throws -> Int {
        await gate.wait()
        return try await base.start(host: host, port: port, accept: accept, failed: failed)
    }
    func close() { base.close() }
    func waitUntilClosed() async { await base.waitUntilClosed() }
}
