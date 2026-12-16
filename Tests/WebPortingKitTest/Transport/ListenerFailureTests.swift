import Foundation
import Testing
@testable import WebPortingKit

private final class FailingTestListener: NativeListener, @unchecked Sendable {
    private let lock = NSLock()
    private var failure: (@Sendable (any Error) -> Void)?
    private var closed = false
    func start(host: String, port: Int, accept: @escaping @Sendable (any NativeConnection) -> Void,
               failed: @escaping @Sendable (any Error) -> Void) async throws -> Int {
        lock.withLock { failure = failed }
        return 12345
    }
    func triggerFailure() {
        let callback = lock.withLock { failure }
        callback?(NativeTransportError.system(5))
    }
    func close() { lock.withLock { closed = true } }
    func waitUntilClosed() async {}
    var isClosed: Bool { lock.withLock { closed } }
}

@Suite("Native listener failure recovery", .timeLimit(.minutes(1)))
struct ListenerFailureTests {
    @Test func storedListenerCallbackDoesNotRetainStoppedServer() async throws {
        let listener = FailingTestListener()
        weak var releasedBackend: NativeHTTPServerBackend<DefaultHTTPRoutingHandler>?
        do {
            let backend = NativeHTTPServerBackend(app: HTTPApplication(), listenerFactory: { listener })
            releasedBackend = backend
            let run = Task { try await backend.start(host: "127.0.0.1", port: 0) }
            for _ in 0..<300 {
                if await backend.boundPort != nil { break }
                try await Task.sleep(for: .milliseconds(2))
            }
            #expect(await backend.boundPort == 12345)
            await backend.stop()
            try await run.value
        }
        for _ in 0..<300 {
            if releasedBackend == nil { break }
            try await Task.sleep(for: .milliseconds(2))
        }
        #expect(releasedBackend == nil)
        // A listener may retain and invoke a callback after its server has gone away.
        listener.triggerFailure()
    }

    @Test func asynchronousListenerFailureTerminatesItsRun() async throws {
        let listener = FailingTestListener()
        let backend = NativeHTTPServerBackend(app: HTTPApplication(), listenerFactory: { listener })
        let run = Task { try await backend.start(host: "127.0.0.1", port: 0) }
        for _ in 0..<300 {
            if await backend.boundPort != nil { break }
            try await Task.sleep(for: .milliseconds(2))
        }
        #expect(await backend.boundPort == 12345)
        listener.triggerFailure()
        await #expect(throws: NativeTransportError.self) { try await run.value }
        #expect(listener.isClosed)
        #expect(await backend.boundPort == nil)
        // A delayed duplicate failure from an old listener must not resurrect its run.
        listener.triggerFailure()
        await backend.stop()
    }

    @Test func concurrentStopsJoinTheSameShutdown() async throws {
        let gate = ServerLifecycleFoundationTests.BindGate()
        var app = HTTPApplication()
        app.get { _ in await gate.wait(); return HTTPResponse() }
        try await NativeServerTests().withServer(app: app, posix: true) { port, backend in
            let response = Task { try await NativeServerTests().fetch(port: port) }
            for _ in 0..<300 {
                if await gate.entered { break }
                try await Task.sleep(for: .milliseconds(2))
            }
            #expect(await gate.entered)
            let shutdown = Task {
                await withTaskGroup(of: Void.self) { group in
                    for _ in 0..<32 { group.addTask { await backend.stop() } }
                }
            }
            for _ in 0..<300 {
                if await backend.isStopping { break }
                try await Task.sleep(for: .milliseconds(2))
            }
            await gate.release()
            _ = try await response.value
            await shutdown.value
            #expect(await backend.boundPort == nil)
        }
    }
}
