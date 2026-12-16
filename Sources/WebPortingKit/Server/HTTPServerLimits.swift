/// Listener admission and per-connection budgets. Values are validated when a server starts.
public struct HTTPServerLimits: Sendable {
    /// Maximum simultaneously admitted TCP connections per listener.
    /// Excess connections are closed before creating request tasks.
    public var maximumConnections: Int = 256
    public var maximumHeaderBytes: Int = 32 * 1024
    public var maximumHeaderCount: Int = 100
    /// Total body bytes accepted per request. Routes may impose a smaller limit.
    public var maximumRequestBodyBytes: Int = 1024 * 1024
    /// Total body bytes emitted per response, including all streaming chunks.
    public var maximumResponseBodyBytes: Int = 64 * 1024 * 1024
    /// Total request body ceiling; excludes headers, trailers and transport framing.
    public var totalRequestBodyByteLimit: Int { maximumRequestBodyBytes }
    /// Total response body ceiling; excludes headers, trailers and transport framing.
    public var totalResponseBodyByteLimit: Int { maximumResponseBodyBytes }
    public var maximumQueuedBodyBytes: Int = 64 * 1024
    public var maximumQueuedBodyChunks: Int = 128
    /// Per-chunk producer budget, not a total response limit.
    public var maximumResponseChunkBytes: Int = 64 * 1024
    /// Absolute request-body and route/response deadlines, not reset by trickle traffic.
    public var requestTimeoutSeconds: Int64 = 30
    public var responseTimeoutSeconds: Int64 = 60
    public var idleTimeoutSeconds: Int64 = 30
    /// Inactivity deadline after a live connection upgrade; refreshed by byte I/O.
    public var connectionIdleTimeoutSeconds: Int64 = 60
    public var shutdownGracePeriodSeconds: Int64 = 5
    public init() {}

    func validate() throws {
        guard maximumConnections > 0, maximumHeaderBytes > 0, maximumHeaderCount > 0,
              maximumRequestBodyBytes >= 0, maximumResponseBodyBytes >= 0, maximumQueuedBodyBytes > 0,
              maximumQueuedBodyChunks > 0, maximumResponseChunkBytes > 0,
              requestTimeoutSeconds > 0, responseTimeoutSeconds > 0,
              idleTimeoutSeconds > 0, connectionIdleTimeoutSeconds > 0, shutdownGracePeriodSeconds >= 0,
              [requestTimeoutSeconds, responseTimeoutSeconds, idleTimeoutSeconds, connectionIdleTimeoutSeconds, shutdownGracePeriodSeconds]
                .allSatisfy({ $0 <= Int64.max / 1_000_000_000 }) else {
            throw HTTPServerError.invalidConfiguration
        }
    }

    func accepts(_ headers: HTTPHeaders, target: String = "") -> Bool {
        guard headers.count <= maximumHeaderCount else { return false }
        var remaining = maximumHeaderBytes
        guard target.utf8.count <= remaining else { return false }
        remaining -= target.utf8.count
        for (name, value) in headers {
            for count in [name.utf8.count, value.utf8.count, 4] {
                guard count <= remaining else { return false }
                remaining -= count
            }
        }
        return true
    }
}

/// Owned by one connection executor (an event loop in the reference backend).
struct HTTPConnectionLifecycle {
    enum Phase: Equatable { case idle, receiving, responding, closed }
    private(set) var phase: Phase = .idle
    private(set) var draining = false
    mutating func beginRequest() -> Bool {
        guard phase == .idle, !draining else { return false }
        phase = .receiving
        return true
    }
    mutating func beginResponse() -> Bool {
        guard phase == .receiving else { return false }
        phase = .responding
        return true
    }
    mutating func finishResponse() -> Bool {
        guard phase == .responding else { return false }
        phase = draining ? .closed : .idle
        return !draining
    }
    mutating func drain() -> Bool {
        draining = true
        if phase == .idle { phase = .closed }
        return phase == .closed
    }
    mutating func close() { phase = .closed }
}
