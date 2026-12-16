#if !hasFeature(Embedded)
import Foundation

actor NativeDeadline {
    private let connection: any NativeConnection
    private var timer: Task<Void, Never>?
    private var work: Task<Void, Never>?
    private var responseStarted = false
    private var expired = false
    init(_ connection: any NativeConnection) { self.connection = connection }
    func install(work: Task<Void, Never>) {
        self.work = work
        if expired { work.cancel() }
    }
    func schedule(seconds: Int64) {
        guard !expired else { return }
        timer?.cancel()
        let connection = connection
        timer = Task {
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            guard !Task.isCancelled else { return }
            self.expired = true
            connection.close()
            self.work?.cancel()
        }
    }
    func beginResponse(seconds: Int64) {
        guard !responseStarted else { return }
        responseStarted = true
        schedule(seconds: seconds)
    }
    func nextRequest(seconds: Int64) { responseStarted = false; schedule(seconds: seconds) }
    func finish() { timer?.cancel(); timer = nil; work = nil }
}
#endif
