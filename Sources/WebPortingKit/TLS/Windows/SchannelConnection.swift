#if os(Windows) && !hasFeature(Embedded)
import CWPKWindows
import Foundation

private final class SchannelSession: @unchecked Sendable {
    private let storage: WindowsStorage
    let handle: OpaquePointer

    init(mode: Int32) throws {
        let storage = WindowsStorage(wpk_win_session_size())
        guard let handle = wpk_win_tls_session_create(storage.pointer, mode) else { throw NativeTransportError.system(8) }
        self.storage = storage
        self.handle = handle
    }

    deinit { wpk_win_tls_session_free(handle) }
}

/// Serializes calls into SSPI. The underlying socket has independent read and write completions.
actor SchannelConnection: NativeConnection {
    private nonisolated let socket: TCPConnection
    private let identity: SchannelIdentity
    private let session: SchannelSession
    private var encrypted = Data()
    private var plaintext = Data()
    private var version: HTTPVersion?
    private var peerClosed = false
    private var reading = false
    private var writing = false
    private var negotiating = false
    private var sendingRecord = false
    private var recordFinished: CheckedContinuation<Void, Never>?
    private var negotiationFinished: CheckedContinuation<Void, Never>?

    init(socket: TCPConnection, identity: SchannelIdentity) throws {
        self.socket = socket
        self.identity = identity
        session = try SchannelSession(mode: identity.mode)
    }

    func handshake() async throws -> HTTPVersion {
        if let version { return version }
        try await negotiate()
        let negotiated: HTTPVersion
        switch wpk_win_tls_protocol(session.handle) {
        case 1: negotiated = .http1_1
        case 2: negotiated = .http2
        default: throw NativeTransportError.invalidReceive
        }
        version = negotiated
        return negotiated
    }

    func receive(maximumBytes: Int) async throws -> NativeReceive {
        guard maximumBytes > 0, version != nil else { throw NativeTransportError.invalidReceive }
        guard !reading, !negotiating else { throw NativeTransportError.concurrentOperation }
        reading = true
        defer { reading = false }
        while plaintext.isEmpty && !peerClosed {
            if encrypted.isEmpty { try await readCiphertext() }
            let session = session.handle
            let (step, bytes) = encrypted.withUnsafeMutableBytes { buffer in
                let step = wpk_win_tls_decrypt(session, buffer.bindMemory(to: UInt8.self).baseAddress, UInt32(buffer.count))
                let data = step.bytes.map { Data(bytes: $0, count: Int(step.count)) } ?? Data()
                return (step, data)
            }
            plaintext.append(bytes)
            encrypted.removeFirst(Int(step.consumed))
            switch step.result {
            case WPK_WIN_TLS_OK:
                guard step.consumed > 0 else { throw NativeTransportError.invalidReceive }
            case WPK_WIN_TLS_INCOMPLETE: try await readCiphertext()
            case WPK_WIN_TLS_CLOSED: peerClosed = true
            case WPK_WIN_TLS_REHANDSHAKE:
                // TLS 1.3 post-handshake messages arrive as SSPI renegotiation.
                try await negotiate()
            default: throw SchannelError(step.error)
            }
        }
        let count = min(maximumBytes, plaintext.count)
        let result = Data(plaintext.prefix(count))
        plaintext.removeFirst(count)
        return NativeReceive(bytes: result, isEOF: peerClosed && plaintext.isEmpty)
    }

    func send(_ bytes: Data) async throws {
        guard version != nil, !peerClosed else { throw NativeTransportError.closed }
        guard !writing else { throw NativeTransportError.concurrentOperation }
        writing = true
        defer { writing = false }
        let session = session.handle
        var offset = 0
        while offset < bytes.count {
            if negotiating {
                await withCheckedContinuation { negotiationFinished = $0 }
            }
            guard !peerClosed else { throw NativeTransportError.closed }
            let messageSize = Int(wpk_win_tls_message_capacity(session))
            let frameSize = Int(wpk_win_tls_frame_capacity(session))
            guard messageSize > 0, frameSize >= messageSize else { throw NativeTransportError.invalidReceive }
            let count = min(messageSize, bytes.count - offset)
            var frame = Data(count: frameSize)
            var used: UInt32 = 0
            let status = bytes.withUnsafeBytes { source in
                frame.withUnsafeMutableBytes { output in
                    wpk_win_tls_encrypt(session, output.bindMemory(to: UInt8.self).baseAddress, UInt32(frameSize),
                                       source.bindMemory(to: UInt8.self).baseAddress?.advanced(by: offset),
                                       UInt32(count), &used)
                }
            }
            guard status == 0 else { throw SchannelError(status) }
            guard used > 0, used <= frameSize else { throw NativeTransportError.invalidReceive }
            frame.count = Int(used)
            try await sendRecord(frame)
            offset += count
        }
    }

    private func sendRecord(_ frame: Data) async throws {
        sendingRecord = true
        defer {
            sendingRecord = false
            let waiter = recordFinished
            recordFinished = nil
            waiter?.resume()
        }
        try await socket.write(HTTPBody(data: frame))
    }

    nonisolated func close() { socket.shutdown() }

    func finish() async {
        defer { close() }
        guard version != nil, !writing, !negotiating else { return }
        let step = wpk_win_tls_shutdown(session.handle, identity.credential)
        if let bytes = step.bytes {
            let token = HTTPBody(data: Data(bytes: bytes, count: Int(step.count)))
            try? await socket.write(token)
        }
    }

    private func negotiate() async throws {
        guard !negotiating else { throw NativeTransportError.concurrentOperation }
        negotiating = true
        defer {
            negotiating = false
            let waiter = negotiationFinished
            negotiationFinished = nil
            waiter?.resume()
        }
        if sendingRecord {
            await withCheckedContinuation { recordFinished = $0 }
        }
        do {
            try await exchangeHandshakeTokens()
        } catch {
            peerClosed = true
            close()
            throw error
        }
    }

    private func exchangeHandshakeTokens() async throws {
        while true {
            if encrypted.isEmpty { try await readCiphertext() }
            let session = session.handle, credential = identity.credential
            let step = encrypted.withUnsafeMutableBytes { buffer in
                wpk_win_tls_handshake(session, credential, buffer.bindMemory(to: UInt8.self).baseAddress, UInt32(buffer.count))
            }
            if let bytes = step.bytes {
                let token = HTTPBody(data: Data(bytes: bytes, count: Int(step.count)))
                try await socket.write(token)
            }
            encrypted.removeFirst(Int(step.consumed))
            switch step.result {
            case WPK_WIN_TLS_OK: return
            case WPK_WIN_TLS_CONTINUE, WPK_WIN_TLS_INCOMPLETE:
                if step.consumed == 0 || encrypted.isEmpty { try await readCiphertext() }
            default: throw SchannelError(step.error)
            }
        }
    }

    private func readCiphertext() async throws {
        let remaining = 256 * 1024 - encrypted.count
        guard remaining > 0 else { throw NativeTransportError.invalidReceive }
        guard let input = try await socket.read(maximumBytes: min(remaining, 16 * 1024)) else { throw NativeTransportError.closed }
        encrypted.append(input.data)
    }
}
#endif
