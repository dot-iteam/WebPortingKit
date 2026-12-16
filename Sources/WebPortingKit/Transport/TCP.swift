/// The native socket error code from Winsock or POSIX.
public struct TCPError: Error, Sendable, Equatable {
    public let code: UInt32
    init(_ code: UInt32) { self.code = code }
}

/// A TCP listener with one outstanding accept. Close cancels a pending accept.
public final class TCPListener: Sendable {
    private let listener: PlatformTCPListener
    public var port: UInt16 { listener.port }

    public init(host: String, port: UInt16) throws(TCPError) {
        listener = try PlatformTCPListener(host: host, port: port)
    }

    public func accept() async throws(TCPError) -> TCPConnection {
        TCPConnection(try await listener.accept())
    }

    public func close() { listener.close() }
}

/// A duplex HTTP/1 transport. One read and one write may proceed concurrently.
public final class TCPConnection: HTTP1Transport, Sendable {
    private let connection: PlatformTCPConnection

    fileprivate init(_ connection: PlatformTCPConnection) {
        self.connection = connection
    }

    public func read(maximumBytes: Int) async throws -> HTTPBody? {
        try await connection.read(maximumBytes: maximumBytes)
    }

    public func write(_ bytes: HTTPBody) async throws {
        try await connection.write(bytes)
    }

    #if hasFeature(Embedded)
    func finishRejection() { connection.finishRejection() }
    #endif

    public func shutdown() { connection.shutdown() }
    public func close() async { shutdown() }
}

#if os(Windows)
public typealias WindowsTCPListener = TCPListener
public typealias WindowsTCPConnection = TCPConnection
public typealias WindowsTCPError = TCPError
#endif
