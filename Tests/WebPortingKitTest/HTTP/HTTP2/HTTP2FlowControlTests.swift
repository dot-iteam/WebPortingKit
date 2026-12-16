import Foundation
import Testing
@testable import WebPortingKit

extension HTTP2Connection {
    /// Test fixture for a peer that has opened streams but has not consumed data yet.
    func installTestStream(_ id: Int, receive: Int = 65535, send: Int = 65535) {
        let pipe = HTTPBodyPipe(byteLimit: 65535, chunkLimit: 16, totalLimit: 65535, demand: {})
        streams[id] = HTTP2Stream(head: .init(version: .http2, method: .POST, uri: "/"), pipe: pipe,
                                  receiveWindow: receive, sendWindow: send)
        lastStream = max(lastStream, id)
    }
    func setTestConnectionWindow(_ value: Int) { sendWindow = value }
    func hasWindowWaiter(_ id: Int) -> Bool { streams[id]?.windowWaiter != nil }
}

@Suite("HTTP/2 flow control and isolation", .timeLimit(.minutes(1)))
struct HTTP2FlowControlTests {
    private func makeConnection(_ wire: NativeWireConnection) -> HTTP2Connection<DefaultHTTPRoutingHandler> {
        HTTP2Connection(connection: wire, exchange: HTTPExchange(app: HTTPApplication(), maximumBodySize: 65535), limits: .init())
    }

    @Test(arguments: [0, 0x7fffffff])
    func invalidStreamWindowDoesNotKillOtherStreams(_ increment: Int) async throws {
        let wire = NativeWireConnection()
        let connection = makeConnection(wire)
        await connection.installTestStream(1)
        await connection.installTestStream(3)
        try await connection.windowUpdate(.init(type: 8, flags: 0, stream: 1, payload: Data(HTTP2Frame.integer(increment))))
        #expect(await connection.streams[1] == nil)
        #expect(await connection.streams[3] != nil)
        #expect(await connection.closed == false)
        let frames = try decodeTestFrames(wire.bytes)
        #expect(frames.contains { $0.type == 3 && $0.stream == 1 && HTTP2Frame.integer($0.payload) == (increment == 0 ? 1 : 3) })
        await connection.terminate()
    }

    @Test func receiveWindowViolationRefundsConnectionCredit() async throws {
        let wire = NativeWireConnection()
        let connection = makeConnection(wire)
        await connection.installTestStream(1, receive: 1)
        await connection.installTestStream(3)
        try await connection.data(.init(type: 0, flags: 0, stream: 1, payload: Data([1, 2])))
        #expect(await connection.streams[1] == nil)
        #expect(await connection.streams[3] != nil)
        #expect(await connection.receiveWindow == 65535)
        await connection.terminate()
    }

    @Test func peerGoawayDrainsActiveRequests() async throws {
        let wire = NativeWireConnection()
        let connection = makeConnection(wire)
        await connection.installTestStream(1)
        try await connection.process(.init(type: 7, flags: 0, stream: 0, payload: Data(repeating: 0, count: 8)))
        #expect(await connection.draining)
        #expect(await connection.streams[1] != nil)
        #expect(!wire.isClosed)
        await connection.remove(1)
        #expect(wire.isClosed)
    }

    @Test func blockedWriterResumesOnlyWhenBothWindowsPermit() async throws {
        let wire = NativeWireConnection()
        let connection = makeConnection(wire)
        await connection.installTestStream(1, send: 0)
        await connection.setTestConnectionWindow(0)
        let send = Task { try await connection.sendData(Data([42]), stream: 1) }
        for _ in 0..<200 {
            if await connection.hasWindowWaiter(1) { break }
            try await Task.sleep(for: .milliseconds(2))
        }
        #expect(await connection.hasWindowWaiter(1))
        try await connection.windowUpdate(.init(type: 8, flags: 0, stream: 0, payload: Data([0, 0, 0, 1])))
        #expect(wire.bytes.isEmpty)
        try await connection.windowUpdate(.init(type: 8, flags: 0, stream: 1, payload: Data([0, 0, 0, 1])))
        try await send.value
        #expect(try decodeTestFrames(wire.bytes).first?.payload == Data([42]))
        #expect(await connection.sendWindow == 0)
        await connection.terminate()
    }

    @Test func cancelledWriterDoesNotWaitForWindowOrDeadline() async throws {
        let wire = NativeWireConnection()
        let connection = makeConnection(wire)
        await connection.installTestStream(1, send: 0)
        let send = Task { try await connection.sendData(Data([42]), stream: 1) }
        for _ in 0..<200 {
            if await connection.hasWindowWaiter(1) { break }
            try await Task.sleep(for: .milliseconds(2))
        }
        send.cancel()
        await #expect(throws: (any Error).self) { try await send.value }
        #expect(await connection.streams[1] == nil)
        await connection.terminate()
    }

    @Test func resetReleasesBlockedWriter() async throws {
        let wire = NativeWireConnection()
        let connection = makeConnection(wire)
        await connection.installTestStream(1, send: 0)
        let send = Task { try await connection.sendData(Data([42]), stream: 1) }
        for _ in 0..<200 {
            if await connection.hasWindowWaiter(1) { break }
            try await Task.sleep(for: .milliseconds(2))
        }
        await connection.reset(1, code: 8)
        await #expect(throws: HTTP2Failure.self) { try await send.value }
        await connection.terminate()
    }
}
