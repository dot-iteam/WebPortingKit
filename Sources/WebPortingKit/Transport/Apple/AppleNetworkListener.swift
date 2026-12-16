#if !hasFeature(Embedded)
#if canImport(Network)
import Foundation
import Network


final class AppleNetworkListener: NativeListener, @unchecked Sendable {
    private let tls: NWProtocolTLS.Options?
    init(tls: NWProtocolTLS.Options? = nil) { self.tls = tls }
    private let lock = NSLock()
    private var listener: NWListener?
    private var startup: CheckedContinuation<Int, any Error>?
    private var closed = false
    private var terminated = false
    private var closeWaiters: [CheckedContinuation<Void, Never>] = []

    func start(host: String, port: Int, accept: @escaping @Sendable (any NativeConnection) -> Void,
               failed: @escaping @Sendable (any Error) -> Void) async throws -> Int {
        guard let portValue = UInt16(exactly: port), let endpointPort = NWEndpoint.Port(rawValue: portValue) else {
            throw HTTPServerError.invalidConfiguration
        }
        let endpointHost = NWEndpoint.Host(host)
        switch endpointHost {
        case .ipv4, .ipv6: break
        default: throw HTTPServerError.invalidConfiguration
        }
        // Interactive HTTP and live streams must not wait for TCP coalescing.
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        let parameters = NWParameters(tls: tls, tcp: tcp)
        parameters.requiredLocalEndpoint = .hostPort(host: endpointHost, port: endpointPort)
        let listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] connection in
            guard let self, !self.lock.withLock({ self.closed }) else { connection.cancel(); return }
            accept(AppleNetworkConnection(connection))
        }
        listener.stateUpdateHandler = { [weak self, weak listener] state in
            guard let self else { return }
            switch state {
            case .ready:
                guard let port = listener?.port else { self.complete(.failure(NativeTransportError.invalidReceive)); return }
                self.complete(.success(Int(port.rawValue)))
            case .failed(let error):
                self.complete(.failure(error))
                failed(error)
                self.close()
            case .cancelled:
                self.complete(.failure(NativeTransportError.closed))
                self.didClose()
            default: break
            }
        }
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                let begin = lock.withLock {
                    guard !closed else { return false }
                    self.listener = listener
                    startup = continuation
                    listener.start(queue: DispatchQueue(label: "WebPortingKit.native.listener"))
                    return true
                }
                if !begin { continuation.resume(throwing: NativeTransportError.closed) }
            }
        } onCancel: { self.close() }
    }
    private func complete(_ result: Result<Int, any Error>) {
        let continuation = lock.withLock { let value = startup; startup = nil; return value }
        continuation?.resume(with: result)
    }
    func close() {
        let listener = lock.withLock { closed = true; return self.listener }
        listener?.cancel()
        if listener == nil { didClose() }
        complete(.failure(NativeTransportError.closed))
    }
    func waitUntilClosed() async {
        await withCheckedContinuation { continuation in
            let ready = lock.withLock {
                if terminated { return true }
                closeWaiters.append(continuation)
                return false
            }
            if ready { continuation.resume() }
        }
    }
    private func didClose() {
        let waiters = lock.withLock {
            terminated = true
            listener = nil
            let value = closeWaiters
            closeWaiters.removeAll()
            return value
        }
        for waiter in waiters { waiter.resume() }
    }

}
#endif
#endif
