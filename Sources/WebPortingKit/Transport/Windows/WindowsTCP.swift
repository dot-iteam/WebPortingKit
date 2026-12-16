#if os(Windows)
import CWPKWindows
import _Concurrency

// Async frames and Schannel sessions need stable addresses across suspension.
// Zig borrows this storage and completes all access before invoking Swift.
final class WindowsStorage: @unchecked Sendable {
    let pointer: UnsafeMutableRawPointer

    init(_ size: Int) {
        pointer = .allocate(byteCount: size, alignment: 16)
    }

    deinit { pointer.deallocate() }
}

/// A TCP listener with overlapped accepts. Call close to cancel pending accepts.
final class PlatformTCPListener: @unchecked Sendable {
    private let socket: OpaquePointer
    private let storage: WindowsStorage
    let port: UInt16

    init(host: String, port: UInt16) throws(TCPError) {
        let storage = WindowsStorage(wpk_win_socket_size())
        var bound: UInt16 = 0
        var error: UInt32 = 0
        guard !host.isEmpty, !host.utf8.contains(0) else { throw TCPError(10022) }
        let hostBytes = host.utf8.map { CChar(bitPattern: $0) } + [0]
        guard let socket = hostBytes.withUnsafeBufferPointer({
            wpk_win_listen(storage.pointer, $0.baseAddress, port, &bound, &error)
        }) else {
            throw TCPError(error)
        }
        self.storage = storage
        self.socket = socket
        self.port = bound
    }

    deinit {
        wpk_win_socket_close(socket)
    }

    func close() { wpk_win_socket_close(socket) }

    func accept() async throws(TCPError) -> PlatformTCPConnection {
        while true {
            do throws(TCPError) { return try await acceptOnce() }
            catch {
                // An aborted AcceptEx client is not a listener failure.
                // ERROR_NETNAME_DELETED, WSAECONNABORTED and WSAECONNRESET.
                guard !Task.isCancelled, [64, 10053, 10054].contains(error.code) else { throw error }
                await Task.yield()
            }
        }
    }

    private func acceptOnce() async throws(TCPError) -> PlatformTCPConnection {
        let operation = WindowsStorage(wpk_win_operation_size())
        defer { _fixLifetime(operation); _fixLifetime(self) }
        let result: Result<PlatformTCPConnection, TCPError> = await withTaskCancellationHandler {
            await withUnsafeContinuation { continuation in
                let completion = WindowsAccept(continuation)
                let context = Unmanaged.passRetained(completion).toOpaque()
                wpk_win_accept(socket, operation.pointer, completion.destination.pointer, context) { context, code, socket in
                    guard let context else { return }
                    let completion = Unmanaged<WindowsAccept>.fromOpaque(context).takeRetainedValue()
                    if let socket {
                        completion.continuation.resume(returning: .success(PlatformTCPConnection(socket: socket, storage: completion.destination)))
                    } else {
                        completion.continuation.resume(returning: .failure(TCPError(code)))
                    }
                }
            }
        } onCancel: { self.close() }
        return try result.get()
    }
}

private final class WindowsAccept {
    let destination = WindowsStorage(wpk_win_socket_size())
    let continuation: UnsafeContinuation<Result<PlatformTCPConnection, TCPError>, Never>
    init(_ continuation: UnsafeContinuation<Result<PlatformTCPConnection, TCPError>, Never>) {
        self.continuation = continuation
    }
}

/// A TCP stream suitable for HTTP1Connection. Use one reader and one writer at a time.
final class PlatformTCPConnection: @unchecked Sendable {
    private let socket: OpaquePointer

    private let storage: WindowsStorage

    fileprivate init(socket: OpaquePointer, storage: WindowsStorage) {
        self.socket = socket
        self.storage = storage
    }

    deinit {
        wpk_win_socket_close(socket)
    }

    func shutdown() { wpk_win_socket_close(socket) }
    func finishRejection() { wpk_win_finish_rejection(socket) }

    func read(maximumBytes: Int) async throws -> HTTPBody? {
        guard maximumBytes > 0 else { throw TCPError(10022) }
        let capacity = UInt32(min(maximumBytes, 64 * 1024))
        let operation = WindowsStorage(wpk_win_operation_size() + Int(capacity))
        defer { _fixLifetime(operation); _fixLifetime(self) }
        let result: Result<HTTPBody?, TCPError> = await withTaskCancellationHandler {
            await withUnsafeContinuation { continuation in
                let context = Unmanaged.passRetained(WindowsRead(continuation)).toOpaque()
                wpk_win_read(socket, operation.pointer, capacity, context) { context, code, bytes, count in
                    guard let context else { return }
                    let completion = Unmanaged<WindowsRead>.fromOpaque(context).takeRetainedValue()
                    if code != 0 {
                        completion.continuation.resume(returning: .failure(TCPError(code)))
                    } else if count > 0, let bytes {
                        let body = HTTPBody(bytes: UnsafeBufferPointer(start: bytes, count: Int(count)))
                        completion.continuation.resume(returning: .success(body))
                    } else if count == 0 {
                        completion.continuation.resume(returning: .success(nil))
                    } else {
                        completion.continuation.resume(returning: .failure(TCPError(13)))
                    }
                }
            }
        } onCancel: { self.shutdown() }
        return try result.get()
    }

    func write(_ bytes: HTTPBody) async throws {
        guard !bytes.isEmpty else { return }
        let result = wpk_win_socket_claim_writer(socket)
        guard result == 0 else { throw TCPError(result) }
        defer { wpk_win_socket_release_writer(socket) }
        var offset = 0
        while offset < bytes.count {
            let amount = min(64 * 1024, bytes.count - offset)
            let sent = try await write(bytes, offset: offset, count: amount)
            guard sent > 0, sent <= amount else { throw TCPError(10053) }
            offset += sent
        }
    }

    private func write(_ bytes: HTTPBody, offset: Int, count: Int) async throws(TCPError) -> Int {
        let operation = WindowsStorage(wpk_win_operation_size() + count)
        defer { _fixLifetime(operation); _fixLifetime(self) }
        let result: Result<Int, TCPError> = await withTaskCancellationHandler {
            await withUnsafeContinuation { continuation in
                bytes.withUnsafeBytes { buffer in
                    let context = Unmanaged.passRetained(WindowsWrite(continuation)).toOpaque()
                    let start = buffer.baseAddress?.assumingMemoryBound(to: UInt8.self).advanced(by: offset)
                    wpk_win_write(socket, operation.pointer, start, UInt32(count), context) { context, code, _, count in
                        guard let context else { return }
                        let completion = Unmanaged<WindowsWrite>.fromOpaque(context).takeRetainedValue()
                        let value: Result<Int, TCPError> = code == 0 ? .success(Int(count)) : .failure(TCPError(code))
                        completion.continuation.resume(returning: value)
                    }
                }
            }
        } onCancel: { self.shutdown() }
        return try result.get()
    }
}

private final class WindowsRead {
    let continuation: UnsafeContinuation<Result<HTTPBody?, TCPError>, Never>
    init(_ continuation: UnsafeContinuation<Result<HTTPBody?, TCPError>, Never>) {
        self.continuation = continuation
    }
}

private final class WindowsWrite {
    let continuation: UnsafeContinuation<Result<Int, TCPError>, Never>
    init(_ continuation: UnsafeContinuation<Result<Int, TCPError>, Never>) {
        self.continuation = continuation
    }
}
#endif
