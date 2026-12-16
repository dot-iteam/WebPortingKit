import Foundation
import Testing
@testable import WebPortingKit

private actor SuspendedHTTP2Handlers {
    private(set) var entered = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []
    func wait() async {
        entered += 1
        await withCheckedContinuation { waiters.append($0) }
    }
    func release() {
        let pending = waiters
        waiters.removeAll()
        for waiter in pending { waiter.resume() }
    }
}

private struct FailedHTTP2Output: NativeConnection {
    func receive(maximumBytes: Int) async throws -> NativeReceive { throw NativeTransportError.closed }
    func send(_ bytes: Data) async throws { throw NativeTransportError.closed }
    func close() {}
}

private actor TerminationCount {
    private(set) var value = 0
    func increment() { value += 1 }
}

@Suite("HTTP/2 security boundaries", .timeLimit(.minutes(1)))
struct HTTP2SecurityTests {
    @Test(arguments: ["/a b", "/a#fragment", "/a\\b", "/%", "/%gg", "/é"])
    func rejectsMalformedPaths(_ path: String) {
        #expect(throws: HTTP2Failure.self) {
            try HTTP2RequestFields.head([":method": "GET", ":scheme": "https", ":path": path, ":authority": "localhost"])
        }
    }

    @Test(arguments: ["user@host", "host/path", "host:bad", "[invalid]", "host name"])
    func rejectsMalformedAuthorities(_ authority: String) {
        #expect(throws: HTTP2Failure.self) {
            try HTTP2RequestFields.head([":method": "GET", ":scheme": "https", ":path": "/", ":authority": authority])
        }
    }

    @Test func rejectsDuplicateHostWithoutAuthority() {
        #expect(throws: HTTP2Failure.self) {
            try HTTP2RequestFields.head(HTTPHeaders([ (":method", "GET"), (":scheme", "https"), (":path", "/"),
                                                     ("host", "first.example"), ("host", "second.example") ]))
        }
    }

    @Test func headerWriteFailureTerminatesResponseProducer() async throws {
        let cleanup = TerminationCount()
        let stream = try HTTPBodyStream(next: { _ in nil }, onTermination: { await cleanup.increment() })
        var app = HTTPApplication()
        app.get { _ in HTTPResponse(stream: stream) }
        let connection = HTTP2Connection(connection: FailedHTTP2Output(), exchange: HTTPExchange(app: app, maximumBodySize: 100), limits: .init())
        try await connection.headers(.init(type: 1, flags: 5, stream: 1,
            payload: HPACKEncoder.encode([":method": "GET", ":scheme": "https", ":path": "/", ":authority": "localhost"])))
        for _ in 0..<100 {
            if await connection.activeHandlers == 0 { break }
            try await Task.sleep(for: .milliseconds(1))
        }
        #expect(await cleanup.value == 1)
        await stream.cancel()
        #expect(await cleanup.value == 1)
        await connection.terminate()
    }

    @Test func handlerAdmissionIsSharedAcrossConnectionsAndReleasedOnCompletion() async throws {
        let gate = SuspendedHTTP2Handlers()
        var app = HTTPApplication()
        app.get { _ in await gate.wait(); return HTTPResponse() }
        let admission = NativeAdmission(limit: 1)
        let first = HTTP2Connection(connection: NativeWireConnection(), exchange: HTTPExchange(app: app, maximumBodySize: 100), limits: .init(), requestAdmission: admission)
        let wire = NativeWireConnection()
        let second = HTTP2Connection(connection: wire, exchange: HTTPExchange(app: app, maximumBodySize: 100), limits: .init(), requestAdmission: admission)
        let block = HPACKEncoder.encode([":method": "GET", ":scheme": "https", ":path": "/", ":authority": "localhost"])
        try await first.headers(.init(type: 1, flags: 5, stream: 1, payload: block))
        for _ in 0..<100 {
            if await gate.entered == 1 { break }
            try await Task.sleep(for: .milliseconds(1))
        }
        await first.terminate()
        try await second.headers(.init(type: 1, flags: 5, stream: 1, payload: block))
        #expect(await second.streams.isEmpty)
        #expect(try decodeTestFrames(wire.bytes).contains { $0.type == 3 && HTTP2Frame.integer($0.payload) == 7 })
        #expect(await gate.entered == 1)
        await gate.release()
        for _ in 0..<100 {
            if await first.activeHandlers == 0 { break }
            try await Task.sleep(for: .milliseconds(1))
        }
        #expect(await first.activeHandlers == 0)
        #expect(admission.acquire() != nil)
        await second.terminate()
    }

    @Test func rapidResetDoesNotReleaseRunningHandlerBudget() async throws {
        let gate = SuspendedHTTP2Handlers()
        var app = HTTPApplication()
        app.get { _ in await gate.wait(); return HTTPResponse() }
        let wire = NativeWireConnection()
        let connection = HTTP2Connection(connection: wire, exchange: HTTPExchange(app: app, maximumBodySize: 100), limits: .init())
        for index in 0..<17 {
            let id = index * 2 + 1
            try await connection.headers(.init(type: 1, flags: 5, stream: id,
                payload: HPACKEncoder.encode([":method": "GET", ":scheme": "https", ":path": "/", ":authority": "localhost"])))
            if index < 16 {
                for _ in 0..<100 {
                    if await gate.entered >= index + 1 { break }
                    try await Task.sleep(for: .milliseconds(1))
                }
            } else { try await Task.sleep(for: .milliseconds(20)) }
            try await connection.process(.init(type: 3, flags: 0, stream: id, payload: Data(repeating: 0, count: 4)))
        }
        #expect(await gate.entered == 16)
        await gate.release()
        await connection.terminate()
    }
}
