#if !hasFeature(Embedded)
#if os(Linux) || canImport(Darwin)
import Foundation
import Dispatch
#if canImport(Musl)
import Musl
#elseif canImport(Glibc)
import Glibc
#else
import Darwin
#endif

/// Linux listener. Also compiled on macOS so its POSIX lifecycle can be exercised locally.
final class POSIXSocketListener: NativeListener, @unchecked Sendable {
    private let queue = DispatchQueue(label: "WebPortingKit.native.accept")
    private var source: DispatchSourceRead?
    private var closed = false
    private var started = false
    private var terminated = false
    private var closeWaiters: [CheckedContinuation<Void, Never>] = []

    func start(host: String, port: Int, accept: @escaping @Sendable (any NativeConnection) -> Void,
               failed: @escaping @Sendable (any Error) -> Void) async throws -> Int {
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                queue.async { [self] in
                    do {
                        guard !self.closed, self.source == nil else { throw NativeTransportError.closed }
                        let (fd, boundPort) = try self.bind(host: host, port: port)
                        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: self.queue)
                        source.setEventHandler { [weak self] in
                            guard let self, !self.closed else { return }
                            for _ in 0..<32 {
                                #if canImport(Musl)
                                let client = Musl.accept(fd, nil, nil)
                                #elseif canImport(Glibc)
                                let client = Glibc.accept(fd, nil, nil)
                                #else
                                let client = Darwin.accept(fd, nil, nil)
                                #endif
                                guard client >= 0 else {
                                    let code = errno
                                    if retryTCPAccept(code) { continue }
                                    if code != EAGAIN && code != EWOULDBLOCK {
                                        failed(NativeTransportError.system(code)); self.close()
                                    }
                                    return
                                }
                                do {
                                    try configureAcceptedTCP(client)
                                    accept(POSIXSocketConnection(descriptor: client))
                                }
                                catch { NativeSocket.close(client) }
                            }
                        }
                        source.setCancelHandler { NativeSocket.close(fd); self.didClose() }
                        self.started = true
                        self.source = source
                        source.resume()
                        continuation.resume(returning: boundPort)
                    } catch { continuation.resume(throwing: error) }
                }
            }
        } onCancel: { self.close() }
    }

    func close() {
        queue.async {
            self.closed = true
            self.source?.cancel()
            self.source = nil
            if !self.started { self.didClose() }
        }
    }

    func waitUntilClosed() async {
        await withCheckedContinuation { continuation in
            queue.async {
                if self.terminated { continuation.resume() }
                else { self.closeWaiters.append(continuation) }
            }
        }
    }
    private func didClose() {
        terminated = true
        let waiters = closeWaiters
        closeWaiters.removeAll()
        for waiter in waiters { waiter.resume() }
    }

    private func bind(host: String, port: Int) throws -> (Int32, Int) {
        guard let port = UInt16(exactly: port) else { throw HTTPServerError.invalidConfiguration }
        do {
            let (fd, bound) = try PlatformTCPListener.bindSocket(host: host, port: port, numericOnly: true)
            return (fd, Int(bound))
        } catch {
            let code = Int32(bitPattern: error.code)
            if code == EADDRNOTAVAIL || code == EINVAL { throw HTTPServerError.invalidConfiguration }
            throw NativeTransportError.system(code)
        }
    }
}
#endif
#endif
