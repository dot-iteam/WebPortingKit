#if !hasFeature(Embedded)
import Foundation

/// Coordinates graceful shutdown with protocol work without exposing an OS socket.
final class NativeConnectionControl: @unchecked Sendable {
    private let lock = NSLock()
    private var active = false
    private var draining = false
    private var shutdownHandler: (@Sendable () -> Void)?

    func beginRequest() -> Bool {
        lock.withLock {
            guard !draining else { return false }
            active = true
            return true
        }
    }
    func finishRequest() -> Bool { lock.withLock { active = false; return !draining } }
    func drain() -> Bool {
        let (idle, handler) = lock.withLock {
            draining = true
            return (!active, shutdownHandler)
        }
        handler?()
        return idle && handler == nil
    }
    func setShutdownHandler(_ handler: (@Sendable () -> Void)?) {
        let call = lock.withLock { shutdownHandler = handler; return draining }
        if call { handler?() }
    }
}
#endif
