#if !hasFeature(Embedded)
import Foundation

struct HTTP2Stream {
    let head: HTTPRequestHead
    let pipe: HTTPBodyPipe
    var receiveWindow: Int
    var sendWindow: Int
    var receivedBytes = 0
    var uncreditedBytes = 0
    var receivedEnd = false
    var task: Task<Void, Never>?
    var timer: Task<Void, Never>?
    var windowWaiter: CheckedContinuation<Void, any Error>?
}
#endif
