#if os(Linux) || canImport(Darwin)
import _Concurrency
#if hasFeature(Embedded)
import CWPKPOSIX
private var errno: Int32 { __errno_location().pointee }
#else
import Dispatch
#if canImport(Darwin)
import Darwin
#elseif canImport(Musl)
import Musl
#else
import Glibc
#endif
#endif

private func socketError(_ code: Int32 = errno) -> TCPError {
    TCPError(UInt32(bitPattern: code))
}

/// Nonblocking descriptor with one lease per direction. Close prevents new
/// operations and delays descriptor reuse until the last waiter exits.
private final class SocketLease: @unchecked Sendable {
    let fd: Int32
    private var lock = pthread_mutex_t()
    private var closed = false
    private var active: UInt8 = 0
    #if !hasFeature(Embedded)
    private var source: DispatchSourceRead?
    #endif

    init(_ descriptor: Int32) throws(TCPError) {
        fd = descriptor
        let status = pthread_mutex_init(&lock, nil)
        guard status == 0 else { throw socketError(status) }
    }

    deinit {
        closeSocket()
        pthread_mutex_destroy(&lock)
    }

    func begin(_ direction: UInt8) throws(TCPError) {
        pthread_mutex_lock(&lock)
        defer { pthread_mutex_unlock(&lock) }
        guard !closed else { throw socketError(ECANCELED) }
        guard active & direction == 0 else { throw socketError(EINPROGRESS) }
        active |= direction
    }

    func end(_ direction: UInt8) {
        pthread_mutex_lock(&lock)
        defer { pthread_mutex_unlock(&lock) }
        active &= ~direction
        if closed && active == 0 { _ = close(fd) }
    }

    func closeSocket() {
        pthread_mutex_lock(&lock)
        defer { pthread_mutex_unlock(&lock) }
        guard !closed else { return }
        closed = true
        #if !hasFeature(Embedded)
        source?.cancel()
        #endif
        if active == 0 { _ = close(fd) }
    }

    var isClosed: Bool {
        pthread_mutex_lock(&lock)
        defer { pthread_mutex_unlock(&lock) }
        return closed
    }

    func wait(_ events: Int16) async throws(TCPError) {
        #if hasFeature(Embedded)
        let failure = await withTaskCancellationHandler {
            await EmbeddedPoller.shared.wait(fd: fd, events: events) { self.isClosed }
        } onCancel: { self.closeSocket() }
        if failure != 0 { throw socketError(failure) }
        #else
        await withUnsafeContinuation { continuation in
            let pending = DispatchSource.makeReadSource(fileDescriptor: fd)
            pending.setEventHandler { [weak self] in self?.cancelWait() }
            pending.setCancelHandler { continuation.resume() }
            pthread_mutex_lock(&lock)
            source = pending
            if closed { pending.cancel() }
            pending.resume()
            pthread_mutex_unlock(&lock)
        }
        #endif
        guard !isClosed else { throw socketError(ECANCELED) }
    }

    #if !hasFeature(Embedded)
    private func cancelWait() {
        pthread_mutex_lock(&lock)
        source?.cancel()
        source = nil
        pthread_mutex_unlock(&lock)
    }
    #endif
}

private func configureTCP(_ fd: Int32) throws(TCPError) {
    #if !hasFeature(Embedded)
    do { try NativeSocket.configure(fd) }
    catch NativeTransportError.system(let code) { throw socketError(code) }
    catch { throw socketError(EIO) }
    #endif
}

/// A peer may disconnect while queued. Linux also passes pending network
/// failures from the accepted socket through accept(2).
func retryTCPAccept(_ code: Int32) -> Bool {
    if code == EINTR || code == ECONNABORTED { return true }
    #if os(Linux)
    return [ENETDOWN, EPROTO, ENOPROTOOPT, EHOSTDOWN, ENONET, EHOSTUNREACH, EOPNOTSUPP, ENETUNREACH].contains(code)
    #else
    return false
    #endif
}

func configureAcceptedTCP(_ fd: Int32) throws(TCPError) {
    try configureTCP(fd)
    var enabled: Int32 = 1
    guard setsockopt(fd, Int32(IPPROTO_TCP), TCP_NODELAY, &enabled,
                     socklen_t(MemoryLayout<Int32>.size)) == 0 else { throw socketError() }
}

/// A TCP listener. Closing it cancels a pending accept.
final class PlatformTCPListener: Sendable {
    private let socket: SocketLease
    let port: UInt16

    init(host: String, port: UInt16) throws(TCPError) {
        let (fd, bound) = try Self.bindSocket(host: host, port: port)
        do { socket = try SocketLease(fd) }
        catch {
            closeDescriptor(fd)
            throw error
        }
        self.port = bound
    }

    static func bindSocket(host: String, port: UInt16, numericOnly: Bool = false) throws(TCPError) -> (Int32, UInt16) {
        guard !host.isEmpty, !host.utf8.contains(0) else { throw socketError(EINVAL) }
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        if numericOnly { hints.ai_flags = AI_NUMERICHOST | AI_PASSIVE }
        #if canImport(Darwin) || canImport(Musl)
        hints.ai_socktype = SOCK_STREAM
        #else
        hints.ai_socktype = Int32(SOCK_STREAM.rawValue)
        #endif
        hints.ai_protocol = Int32(IPPROTO_TCP)
        var addresses: UnsafeMutablePointer<addrinfo>?
        let name = host.utf8.map { CChar(bitPattern: $0) } + [0]
        let service = String(port).utf8.map { CChar(bitPattern: $0) } + [0]
        guard getaddrinfo(name, service, &hints, &addresses) == 0, let first = addresses else {
            throw socketError(EADDRNOTAVAIL)
        }
        defer { freeaddrinfo(first) }
        var current: UnsafeMutablePointer<addrinfo>? = first
        var failure = socketError(EADDRNOTAVAIL)
        while let address = current?.pointee {
            current = address.ai_next
            do {
                return try listenOn(address)
            } catch { failure = error }
        }
        throw failure
    }

    private static func listenOn(_ address: addrinfo) throws(TCPError) -> (Int32, UInt16) {
        let fd = makeSocket(address)
        guard fd >= 0 else { throw socketError() }
        var transferred = false
        defer { if !transferred { closeDescriptor(fd) } }
        try configureTCP(fd)
        var reuse: Int32 = 1
        guard setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, 4) == 0,
              bind(fd, address.ai_addr, address.ai_addrlen) == 0, listen(fd, 128) == 0 else { throw socketError() }
        var storage = sockaddr_storage()
        var size = socklen_t(MemoryLayout<sockaddr_storage>.size)
        let result = withUnsafeMutablePointer(to: &storage) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &size) }
        }
        guard result == 0 else { throw socketError() }
        let port = withUnsafePointer(to: storage) { pointer in
            if address.ai_family == AF_INET6 {
                return pointer.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { UInt16(bigEndian: $0.pointee.sin6_port) }
            }
            return pointer.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt16(bigEndian: $0.pointee.sin_port) }
        }
        transferred = true
        return (fd, port)
    }

    func close() { socket.closeSocket() }

    func accept() async throws(TCPError) -> PlatformTCPConnection {
        try socket.begin(1)
        defer { socket.end(1) }
        let result: Result<PlatformTCPConnection, TCPError> = await withTaskCancellationHandler {
            await acceptResult()
        } onCancel: { self.close() }
        return try result.get()
    }

    private func acceptResult() async -> Result<PlatformTCPConnection, TCPError> {
        do { return .success(try await nextConnection()) }
        catch { return .failure(error) }
    }

    private func nextConnection() async throws(TCPError) -> PlatformTCPConnection {
        while !socket.isClosed {
            let client = acceptDescriptor(socket.fd)
            if client >= 0 {
                do {
                    try configureAcceptedTCP(client)
                    return try PlatformTCPConnection(client)
                } catch {
                    closeDescriptor(client)
                    throw error
                }
            }
            let code = errno
            if retryTCPAccept(code) { await Task.yield(); continue }
            guard code == EAGAIN || code == EWOULDBLOCK else { throw socketError(code) }
            try await socket.wait(Int16(POLLIN))
        }
        throw socketError(ECANCELED)
    }
}

private func makeSocket(_ address: addrinfo) -> Int32 {
    #if hasFeature(Embedded)
    socket(address.ai_family, address.ai_socktype | Int32(SOCK_NONBLOCK.rawValue | SOCK_CLOEXEC.rawValue), address.ai_protocol)
    #else
    socket(address.ai_family, address.ai_socktype, address.ai_protocol)
    #endif
}
private func acceptDescriptor(_ fd: Int32) -> Int32 {
    #if hasFeature(Embedded)
    accept4(fd, nil, nil, Int32(SOCK_NONBLOCK.rawValue | SOCK_CLOEXEC.rawValue))
    #else
    accept(fd, nil, nil)
    #endif
}
private func closeDescriptor(_ fd: Int32) { _ = close(fd) }

/// A duplex HTTP/1 transport with one reader and one writer.
final class PlatformTCPConnection: Sendable {
    #if hasFeature(Embedded)
    private let socket: SocketLease
    fileprivate init(_ fd: Int32) throws(TCPError) { socket = try SocketLease(fd) }
    func shutdown() { socket.closeSocket() }

    func finishRejection() {
        guard (try? socket.begin(1)) != nil else { return }
        defer { socket.end(1) }
        _ = CWPKPOSIX.shutdown(socket.fd, Int32(SHUT_WR))
        // Drain at most 64 KiB already queued. The descriptor is nonblocking.
        var buffer = [UInt8](repeating: 0, count: 4096)
        for _ in 0..<16 {
            let count = buffer.withUnsafeMutableBytes { recv(socket.fd, $0.baseAddress, $0.count, 0) }
            if count <= 0 { break }
        }
    }

    func read(maximumBytes: Int) async throws -> HTTPBody? {
        guard maximumBytes > 0 else { throw socketError(EINVAL) }
        try socket.begin(1)
        defer { socket.end(1) }
        var bytes = [UInt8](repeating: 0, count: min(maximumBytes, 65536))
        while !socket.isClosed {
            guard !Task.isCancelled else { throw socketError(ECANCELED) }
            let n = bytes.withUnsafeMutableBytes { recv(socket.fd, $0.baseAddress, $0.count, 0) }
            if n == 0 { return nil }
            if n > 0 { return HTTPBody(bytes: bytes.prefix(n)) }
            if errno == EINTR { continue }
            guard errno == EAGAIN || errno == EWOULDBLOCK else { throw socketError() }
            try await socket.wait(Int16(POLLIN))
        }
        throw socketError(ECANCELED)
    }

    func write(_ bytes: HTTPBody) async throws {
        try socket.begin(2)
        defer { socket.end(2) }
        var offset = 0
        while offset < bytes.count {
            guard !Task.isCancelled else { throw socketError(ECANCELED) }
            guard !socket.isClosed else { throw socketError(ECANCELED) }
            let n = bytes.withUnsafeBytes {
                send(socket.fd, $0.baseAddress?.advanced(by: offset), min(65536, $0.count - offset), Int32(MSG_NOSIGNAL))
            }
            if n > 0 { offset += n; continue }
            if n == 0 { throw socketError(EPIPE) }
            if errno == EINTR { continue }
            guard errno == EAGAIN || errno == EWOULDBLOCK else { throw socketError() }
            try await socket.wait(Int16(POLLOUT))
        }
    }
    #else
    private let socket: POSIXSocketConnection
    fileprivate init(_ fd: Int32) throws(TCPError) { socket = POSIXSocketConnection(descriptor: fd) }
    deinit { socket.close() }
    func shutdown() { socket.close() }

    func read(maximumBytes: Int) async throws -> HTTPBody? {
        let chunk = try await socket.receive(maximumBytes: min(maximumBytes, 65536))
        return chunk.isEOF ? nil : HTTPBody(data: chunk.bytes)
    }

    func write(_ bytes: HTTPBody) async throws { try await socket.send(bytes.data) }
    #endif

}
#endif
