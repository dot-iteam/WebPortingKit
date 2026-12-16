#if !hasFeature(Embedded)
#if canImport(Network)
import Foundation
import Network
import Security

/// Network.framework owns connection synchronization. No unbounded receive loop is installed.
final class AppleNetworkConnection: NativeConnection, @unchecked Sendable {
    private let connection: NWConnection
    private let lock = NSLock()
    private var readiness: Result<HTTPVersion, any Error>?
    private var readyWaiter: CheckedContinuation<HTTPVersion, any Error>?
    init(_ connection: NWConnection) {
        self.connection = connection
        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                var version = HTTPVersion.http1_1
                if let metadata = connection.metadata(definition: NWProtocolTLS.definition) as? NWProtocolTLS.Metadata,
                   let name = sec_protocol_metadata_get_negotiated_protocol(metadata.securityProtocolMetadata),
                   String(cString: name) == "h2" { version = .http2 }
                self.completeReadiness(.success(version))
            case .failed(let error): self.completeReadiness(.failure(error))
            case .cancelled: self.completeReadiness(.failure(NativeTransportError.closed))
            default: break
            }
        }
        connection.start(queue: DispatchQueue(label: "WebPortingKit.native.connection"))
    }
    private func completeReadiness(_ result: Result<HTTPVersion, any Error>) {
        let waiter = lock.withLock {
            if readiness != nil { return Optional<CheckedContinuation<HTTPVersion, any Error>>.none }
            readiness = result
            let value = readyWaiter
            readyWaiter = nil
            return value
        }
        waiter?.resume(with: result)
    }
    func handshake() async throws -> HTTPVersion {
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                let result: Result<HTTPVersion, any Error>? = lock.withLock {
                    if let readiness { return readiness }
                    if readyWaiter != nil { return Result<HTTPVersion, any Error>.failure(NativeTransportError.concurrentOperation) }
                    readyWaiter = continuation
                    return nil
                }
                if let result { continuation.resume(with: result) }
            }
        } onCancel: { self.close() }
    }
    func receive(maximumBytes: Int) async throws -> NativeReceive {
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                connection.receive(minimumIncompleteLength: 1, maximumLength: maximumBytes) { data, _, eof, error in
                    if let error { continuation.resume(throwing: error) }
                    else { continuation.resume(returning: NativeReceive(bytes: data ?? Data(), isEOF: eof)) }
                }
            }
        } onCancel: { self.close() }
    }
    func send(_ bytes: Data) async throws {
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                connection.send(content: bytes, completion: .contentProcessed { error in
                    if let error { continuation.resume(throwing: error) }
                    else { continuation.resume() }
                })
            }
        } onCancel: { self.close() }
    }
    func close() { connection.cancel() }
}

#endif
#endif
