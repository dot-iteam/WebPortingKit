#if !hasFeature(Embedded)
import Foundation

/// Serializes frames and keeps each HEADERS/CONTINUATION sequence contiguous.
actor HTTP2FrameWriter {
    let connection: any NativeConnection
    private var busy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    init(connection: any NativeConnection) { self.connection = connection }
    private func acquire() async {
        if busy { await withCheckedContinuation { waiters.append($0) } }
        else { busy = true }
    }
    private func release() {
        if waiters.isEmpty { busy = false }
        else { waiters.removeFirst().resume() }
    }
    func send(_ frame: HTTP2Frame) async throws {
        await acquire()
        defer { release() }
        try Task.checkCancellation()
        do { try await connection.send(frame.bytes) }
        catch {
            // A failed write may have emitted only a prefix of a frame.
            connection.close()
            throw error
        }
    }
    func headers(_ block: Data, stream: Int, endStream: Bool) async throws {
        await acquire()
        defer { release() }
        try Task.checkCancellation()
        var offset = 0
        do {
            repeat {
                try Task.checkCancellation()
                let count = min(16384, block.count - offset)
                let last = offset + count == block.count
                let frame = HTTP2Frame(type: offset == 0 ? 1 : 9,
                                       flags: (last ? 4 : 0) | (offset == 0 && endStream ? 1 : 0), stream: stream,
                                       payload: Data(block.dropFirst(offset).prefix(count)))
                try await connection.send(frame.bytes)
                offset += count
            } while offset < block.count
        } catch {
            // HPACK/header blocks cannot be abandoned midway and followed by another stream.
            connection.close()
            throw error
        }
    }
}
#endif
