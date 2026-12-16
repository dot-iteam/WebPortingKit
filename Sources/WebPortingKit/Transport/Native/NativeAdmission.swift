#if !hasFeature(Embedded)
import Foundation

/// Admission happens in the listener callback, before creating a Swift task.
final class NativeAdmission: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    private let limit: Int
    init(limit: Int) { self.limit = limit }
    func acquire() -> NativeConnectionPermit? {
        lock.withLock {
            guard count < limit else { return nil }
            count += 1
            return NativeConnectionPermit(admission: self)
        }
    }
    fileprivate func release() { lock.withLock { count -= 1 } }
}

final class NativeConnectionPermit: Sendable {
    private let admission: NativeAdmission
    fileprivate init(admission: NativeAdmission) { self.admission = admission }
    deinit { admission.release() }
}
#endif
