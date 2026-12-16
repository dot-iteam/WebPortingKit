import Foundation
import Testing
@testable import WebPortingKit

/// In-memory byte transport: exercises the production parser, exchange and encoder.
final class NativeWireConnection: NativeConnection, @unchecked Sendable {
    private let lock = NSLock()
    private var input = Data()
    private var output = Data()
    private var writes = 0
    private var closed = false
    private var waiter: (Int, CheckedContinuation<NativeReceive, any Error>)?

    func feed(_ text: String) { feed(Data(text.utf8)) }

    func feed(_ bytes: Data) {
        let pending = lock.withLock { () -> (CheckedContinuation<NativeReceive, any Error>, NativeReceive)? in
            input.append(bytes)
            guard let (size, continuation) = waiter else { return nil }
            waiter = nil
            return (continuation, take(size))
        }
        if let (continuation, value) = pending { continuation.resume(returning: value) }
    }
    private func take(_ size: Int) -> NativeReceive {
        let bytes = Data(input.prefix(size))
        input.removeFirst(bytes.count)
        return NativeReceive(bytes: bytes, isEOF: closed && input.isEmpty)
    }
    func receive(maximumBytes: Int) async throws -> NativeReceive {
        try await withCheckedThrowingContinuation { continuation in
            let value = lock.withLock { () -> NativeReceive? in
                if !input.isEmpty || closed { return take(maximumBytes) }
                precondition(waiter == nil)
                waiter = (maximumBytes, continuation)
                return nil
            }
            if let value { continuation.resume(returning: value) }
        }
    }
    func send(_ bytes: Data) throws {
        try lock.withLock {
            guard !closed else { throw NativeTransportError.closed }
            output.append(bytes)
            writes += 1
        }
    }
    func close() {
        let continuation = lock.withLock {
            closed = true
            let continuation = waiter?.1
            waiter = nil
            return continuation
        }
        continuation?.resume(returning: NativeReceive(bytes: Data(), isEOF: true))
    }
    var sendCount: Int { lock.withLock { writes } }
    var bytes: Data { lock.withLock { output } }
    var text: String { lock.withLock { String(decoding: output, as: UTF8.self) } }
    var isClosed: Bool { lock.withLock { closed } }
}

func wireResponse(_ wire: String, app: HTTPApplication<DefaultHTTPRoutingHandler>,
                  limits: HTTPServerLimits = .init()) async -> String {
    let connection = NativeWireConnection()
    connection.feed(wire)
    await NativeHTTPConnection.serve(connection, exchange: HTTPExchange(app: app, maximumBodySize: limits.maximumRequestBodyBytes), limits: limits)
    return connection.text
}

func requestWire(method: String = "GET", path: String = "/", headers: String = "", body: String = "") -> String {
    "\(method) \(path) HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\(headers)\r\n\(body)"
}
