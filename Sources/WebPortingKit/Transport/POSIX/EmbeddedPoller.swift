#if os(Linux) && hasFeature(Embedded)
import CWPKPOSIX
import _Concurrency

/// Embedded Swift's cooperative executor needs a runnable job while awaiting I/O.
/// Poll every outstanding descriptor together, with one bounded wait per turn.
/// Each caller retains its descriptor lease until its continuation returns.
actor EmbeddedPoller {
    static let shared = EmbeddedPoller()

    private struct Waiter {
        let closed: @Sendable () -> Bool
        let completion: UnsafeContinuation<Int32, Never>
    }

    private var descriptors: [pollfd] = []
    private var waiters: [Waiter] = []
    private var timers: [(deadline: UInt64, completion: UnsafeContinuation<Void, Never>)] = []
    private var running = false

    func wait(fd: Int32, events: Int16, closed: @escaping @Sendable () -> Bool) async -> Int32 {
        await withUnsafeContinuation { completion in
            descriptors.append(pollfd(fd: fd, events: events, revents: 0))
            waiters.append(Waiter(closed: closed, completion: completion))
            startIfNeeded()
        }
    }

    func sleep(until deadline: UInt64) async {
        await withUnsafeContinuation { completion in
            timers.append((deadline, completion))
            startIfNeeded()
        }
    }

    private func startIfNeeded() {
        guard !running else { return }
        running = true
        Task { await run() }
    }

    private func run() async {
        while !descriptors.isEmpty || !timers.isEmpty {
            await Task.yield()
            let count = descriptors.count
            let result = descriptors.withUnsafeMutableBufferPointer {
                poll($0.baseAddress, nfds_t(count), 1)
            }
            let failure = result < 0 ? __errno_location().pointee : 0
            if failure != EINTR {
                for index in descriptors.indices.reversed() {
                    let waiter = waiters[index]
                    guard failure != 0 || descriptors[index].revents != 0 || waiter.closed() else { continue }
                    // Swap removal keeps a burst of completions linear in the number of sockets.
                    descriptors.swapAt(index, descriptors.count - 1)
                    waiters.swapAt(index, waiters.count - 1)
                    descriptors.removeLast()
                    waiters.removeLast()
                    waiter.completion.resume(returning: failure)
                }
            }
            let now = EmbeddedClock.milliseconds
            for index in timers.indices.reversed() where timers[index].deadline <= now {
                timers.remove(at: index).completion.resume()
            }
        }
        running = false
    }
}
#endif
