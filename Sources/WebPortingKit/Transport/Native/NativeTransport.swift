#if !hasFeature(Embedded)
import Foundation

/// One bounded receive operation, including EOF that may accompany the final bytes.
struct NativeReceive: Sendable {
    let bytes: Data
    let isEOF: Bool
}

/// Byte transport only: no HTTP, TLS, or platform objects cross this boundary.
protocol NativeConnection: Sendable {
    func handshake() async throws -> HTTPVersion
    func receive(maximumBytes: Int) async throws -> NativeReceive
    func send(_ bytes: Data) async throws
    func close()
    func finish() async
}

protocol NativeListener: Sendable {
    func start(host: String, port: Int,
               accept: @escaping @Sendable (any NativeConnection) -> Void,
               failed: @escaping @Sendable (any Error) -> Void) async throws -> Int
    func close()
    func waitUntilClosed() async
}

enum NativeTransportError: Error, Sendable {
    case closed, concurrentOperation, invalidReceive, unsupportedPlatform
    case system(Int32)
}

func makeNativeListener(identity: HTTPServerIdentity = .http) throws -> any NativeListener {
    #if canImport(Network)
    if case .secure(let pair, let mode) = identity {
        return AppleNetworkListener(tls: try makeAppleTLSOptions(identity: pair, mode: mode))
    }
    return AppleNetworkListener()
    #elseif os(Linux)
    return POSIXSocketListener()
    #elseif os(Windows)
    if case .secure(let pair, let mode) = identity {
        return WindowsNativeListener(tls: try SchannelIdentity(identity: pair, mode: mode))
    }
    return WindowsNativeListener()
    #else
    throw NativeTransportError.unsupportedPlatform
    #endif
}


extension NativeConnection {
    func handshake() async throws -> HTTPVersion { .http1_1 }
    func finish() async { close() }
}
#endif
