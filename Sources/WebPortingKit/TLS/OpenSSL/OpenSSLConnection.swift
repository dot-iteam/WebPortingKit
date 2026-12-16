#if !hasFeature(Embedded)
#if os(Linux)
import Foundation
internal import CWPKOpenSSL

/// OpenSSL owns record processing; the underlying OS connection owns readiness and cancellation.
/// Every OpenSSL call and its error classification occur synchronously on the same thread.
actor OpenSSLConnection: NativeConnection {
    nonisolated let connection: any NativeConnection
    private let context: OpenSSLContext
    private let storage: OpenSSLSession
    private var session: OpaquePointer { storage.handle }
    private var handshaking = false
    private var reading = false
    private var writing = false
    private var flushing = false
    private var flushWaiters: [CheckedContinuation<Void, Never>] = []
    private var receiving = false
    private var receiveWaiters: [CheckedContinuation<Void, Never>] = []
    private var established = false

    init(connection: any NativeConnection, context: OpenSSLContext) throws {
        guard let session = wpk_tls_session_create(context.handle) else {
            throw HTTPServerError.invalidConfiguration
        }
        self.connection = connection
        self.context = context
        self.storage = OpenSSLSession(handle: session)
    }


    func handshake() async throws -> HTTPVersion {
        guard !handshaking, !reading, !writing else { throw NativeTransportError.concurrentOperation }
        handshaking = true
        defer { handshaking = false }
        while !established {
            try Task.checkCancellation()
            let result = wpk_tls_handshake(session)
            try await flush()
            if result == 1 { established = true; break }
            try await advance(result)
        }
        if wpk_tls_protocol(session) == 2 { return .http2 }
        guard !context.requiresHTTP2 else { throw NativeTransportError.invalidReceive }
        return .http1_1
    }

    func receive(maximumBytes: Int) async throws -> NativeReceive {
        guard established, maximumBytes > 0 else { throw NativeTransportError.invalidReceive }
        guard !reading else { throw NativeTransportError.concurrentOperation }
        reading = true
        defer { reading = false }
        while true {
            try Task.checkCancellation()
            var bytes = Data(count: min(maximumBytes, 64 * 1024))
            var count = 0
            let result = bytes.withUnsafeMutableBytes { raw in
                wpk_tls_read(session, raw.bindMemory(to: UInt8.self).baseAddress, raw.count, &count)
            }
            try await flush()
            if result == 1 {
                bytes.count = count
                return NativeReceive(bytes: bytes, isEOF: false)
            }
            if result == 0 { return NativeReceive(bytes: Data(), isEOF: true) }
            try await advance(result)
        }
    }

    func send(_ bytes: Data) async throws {
        guard established else { throw NativeTransportError.invalidReceive }
        guard !writing else { throw NativeTransportError.concurrentOperation }
        writing = true
        defer { writing = false }
        var offset = 0
        while offset < bytes.count {
            try Task.checkCancellation()
            var written = 0
            let result = bytes.withUnsafeBytes { raw in
                wpk_tls_write(session, raw.bindMemory(to: UInt8.self).baseAddress?.advanced(by: offset),
                              min(16 * 1024, raw.count - offset), &written)
            }
            try await flush()
            if result == 1 { offset += written }
            else { try await advance(result) }
        }
    }

    func finish() async {
        guard !reading, !writing, established else { connection.close(); return }
        writing = true
        _ = wpk_tls_shutdown(session)
        try? await flush()
        writing = false
        await connection.finish()
    }

    nonisolated func close() { connection.close() }

    private func advance(_ result: Int32) async throws {
        if result == -3 { return }
        guard result == -2 else { throw NativeTransportError.closed }
        if receiving {
            await withCheckedContinuation { receiveWaiters.append($0) }
            return
        }
        receiving = true
        defer {
            receiving = false
            let waiters = receiveWaiters
            receiveWaiters.removeAll()
            for waiter in waiters { waiter.resume() }
        }
        let received = try await connection.receive(maximumBytes: 16 * 1024)
        // TLS EOF without close_notify is a truncated TLS stream, not a valid HTTP EOF.
        guard !received.bytes.isEmpty else { throw NativeTransportError.closed }
        let accepted = received.bytes.withUnsafeBytes { raw in
            wpk_tls_feed(session, raw.bindMemory(to: UInt8.self).baseAddress, raw.count)
        }
        guard accepted == 1 else { throw NativeTransportError.invalidReceive }
    }

    private func flush() async throws {
        if flushing { await withCheckedContinuation { flushWaiters.append($0) } }
        else { flushing = true }
        defer {
            if flushWaiters.isEmpty { flushing = false }
            else { flushWaiters.removeFirst().resume() }
        }
        while true {
            var bytes = Data(count: 16 * 1024)
            let count = bytes.withUnsafeMutableBytes { raw in
                wpk_tls_drain(session, raw.bindMemory(to: UInt8.self).baseAddress, raw.count)
            }
            guard count >= 0 else { throw NativeTransportError.closed }
            if count == 0 { return }
            bytes.count = Int(count)
            try await connection.send(bytes)
        }
    }
}
#endif
#endif
