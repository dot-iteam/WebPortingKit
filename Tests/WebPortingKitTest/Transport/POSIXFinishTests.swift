#if os(Linux) || canImport(Darwin)
import Foundation
import Testing
#if canImport(Musl)
import Musl
#elseif canImport(Glibc)
import Glibc
#else
import Darwin
#endif
@testable import WebPortingKit

@Suite("Bounded POSIX connection shutdown")
struct POSIXFinishTests {
    private func pair() throws -> (POSIXSocketConnection, POSIXSocketConnection) {
        var descriptors: [Int32] = [-1, -1]
        guard socketpair(AF_UNIX, NativeSocket.stream, 0, &descriptors) == 0 else {
            throw NativeTransportError.system(errno)
        }
        do {
            try NativeSocket.configure(descriptors[0])
            try NativeSocket.configure(descriptors[1])
        } catch {
            descriptors.forEach { NativeSocket.close($0) }
            throw error
        }
        return (POSIXSocketConnection(descriptor: descriptors[0]), POSIXSocketConnection(descriptor: descriptors[1]))
    }

    @Test(.timeLimit(.minutes(1))) func endpointHandoffOverSocket() async throws {
        let (server, peer) = try pair()
        defer { server.close(); peer.close() }
        var app = HTTPApplication()
        app.connectionEndpoint("/echo") { _ in
            HTTPConnectionUpgrade(protocolName: "echo") { stream in
                var received = Data()
                while received.count < 6 {
                    guard let chunk = try await stream.read(maximumBytes: 6 - received.count) else {
                        throw HTTPConnectionStreamError.closed
                    }
                    received.append(chunk.data)
                }
                try await stream.write(HTTPBody(data: received))
            }
        }
        let exchange = HTTPExchange(app: app, maximumBodySize: 1024)
        let serving = Task { await NativeHTTPConnection.serve(server, exchange: exchange, limits: .init()) }
        defer { serving.cancel() }
        try await peer.send(Data("GET /echo HTTP/1.1\r\nHost: localhost\r\nConnection: Upgrade\r\nUpgrade: echo\r\n\r\nabc".utf8))
        var response = Data()
        while response.range(of: Data("\r\n\r\n".utf8)) == nil {
            let chunk = try await peer.receive(maximumBytes: 4096)
            response.append(chunk.bytes)
            #expect(!chunk.isEOF)
            if chunk.isEOF { break }
        }
        // The second payload is sent only after the handshake: this exercises
        // both the parser's buffered bytes and subsequent descriptor readiness.
        try await peer.send(Data("def".utf8))
        while true {
            let chunk = try await peer.receive(maximumBytes: 4096)
            response.append(chunk.bytes)
            if chunk.isEOF { break }
        }
        await serving.value
        let text = String(decoding: response, as: UTF8.self)
        #expect(text.hasPrefix("HTTP/1.1 101 Switching Protocols\r\n"))
        #expect(text.hasSuffix("\r\n\r\nabcdef"))
    }

    @Test func finalBytesArriveBeforeEOFDespiteUnreadInput() async throws {
        let (server, peer) = try pair()
        defer { server.close(); peer.close() }
        try await peer.send(Data(repeating: 42, count: 4096))
        try await server.send(Data("final error".utf8))
        let finishing = Task { await server.finish() }
        var received = Data()
        while true {
            let part = try await peer.receive(maximumBytes: 100)
            received.append(part.bytes)
            if part.isEOF { break }
        }
        #expect(received == Data("final error".utf8))
        peer.close()
        await finishing.value
        await server.finish() // Repeated shutdown is safe.
    }

    @Test(.timeLimit(.minutes(1))) func silentPeerCannotKeepShutdownAlive() async throws {
        let (server, peer) = try pair()
        defer { server.close(); peer.close() }
        // Keep the peer open. A watchdog releases the continuation if the
        // drain deadline is missing, with headroom for instrumented CI runs.
        let watchdog = Task {
            do { try await Task.sleep(for: .seconds(15)) }
            catch { return false }
            server.close()
            return true
        }
        await server.finish()
        watchdog.cancel()
        #expect(await watchdog.value == false)
        await #expect(throws: (any Error).self) { try await server.send(Data([1])) }
    }

    @Test func shutdownResolvesPendingReadAndCancellation() async throws {
        let (server, peer) = try pair()
        defer { peer.close() }
        let read = Task { try await server.receive(maximumBytes: 1) }
        let finishing = Task { await server.finish() }
        finishing.cancel()
        await finishing.value
        do {
            _ = try await read.value
            Issue.record("Shutdown must reject the pending read")
        } catch {}
    }
}
#endif
