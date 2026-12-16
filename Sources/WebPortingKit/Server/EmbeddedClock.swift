#if hasFeature(Embedded)
import _Concurrency
#if os(Linux)
import CWPKPOSIX
#elseif os(Windows)
import CWPKWindows
#endif

/// Monotonic time for transport deadlines. Embedded Swift 6.4 lacks Task.sleep.
enum EmbeddedClock {
    static var milliseconds: UInt64 {
        #if os(Windows)
        wpk_win_milliseconds()
        #else
        var time = timespec()
        clock_gettime(CLOCK_MONOTONIC, &time)
        return UInt64(time.tv_sec) * 1000 + UInt64(time.tv_nsec) / 1_000_000
        #endif
    }

    static func tick() async -> Bool {
        #if os(Windows)
        return await withUnsafeContinuation { continuation in
            let wake = Wake(continuation)
            let retained = Unmanaged.passRetained(wake)
            wake.tick.pointee.context = retained.toOpaque()
            wake.tick.pointee.notify = { pointer in
                let wake = Unmanaged<Wake>.fromOpaque(pointer!).takeRetainedValue()
                wake.continuation.resume(returning: true)
            }
            if wpk_win_schedule_tick(wake.tick) == 0 {
                retained.release()
                continuation.resume(returning: false)
            }
        }
        #else
        await EmbeddedPoller.shared.sleep(until: milliseconds + 100)
        return true
        #endif
    }

    #if os(Windows)
    private final class Wake {
        let continuation: UnsafeContinuation<Bool, Never>
        // Win32 retains the callback record beyond the scheduling call.
        let tick = UnsafeMutablePointer<wpk_win_tick>.allocate(capacity: 1)
        deinit {
            tick.deinitialize(count: 1)
            tick.deallocate()
        }
        init(_ continuation: UnsafeContinuation<Bool, Never>) {
            self.continuation = continuation
            tick.initialize(to: wpk_win_tick())
        }
    }
    #endif
}
#endif
