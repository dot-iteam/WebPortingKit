#if !hasFeature(Embedded)
#if os(Linux) || canImport(Darwin)
import Foundation
import Dispatch
#if canImport(Musl)
import Musl
#elseif canImport(Glibc)
import Glibc
#else
import Darwin
#endif

/// All descriptor and continuation state is confined to queue. No thread blocks on socket I/O.
/// Dispatch sources own a descriptor lease until their cancellation handler runs.
final class POSIXSocketConnection: NativeConnection, @unchecked Sendable {
    private let queue = DispatchQueue(label: "WebPortingKit.native.socket")
    private var descriptor: Int32
    private var closed = false
    private var leases = 0
    private var readSource: DispatchSourceRead?
    private var writeSource: DispatchSourceWrite?
    private var reader: CheckedContinuation<NativeReceive, any Error>?
    private var readSize = 0
    private var writer: CheckedContinuation<Void, any Error>?
    private var output = Data()
    private var outputOffset = 0
    private var finisher: CheckedContinuation<Void, Never>?
    private var drainedBytes = 0

    init(descriptor: Int32) { self.descriptor = descriptor }

    func receive(maximumBytes: Int) async throws -> NativeReceive {
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { continuation in
                queue.async {
                    guard !self.closed, self.finisher == nil else { continuation.resume(throwing: NativeTransportError.closed); return }
                    guard self.reader == nil else { continuation.resume(throwing: NativeTransportError.concurrentOperation); return }
                    guard maximumBytes > 0 else { continuation.resume(throwing: NativeTransportError.invalidReceive); return }
                    self.reader = continuation
                    self.readSize = maximumBytes
                    self.readReady()
                }
            }
        } onCancel: { self.close() }
    }

    func send(_ bytes: Data) async throws {
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                queue.async {
                    guard !self.closed, self.finisher == nil else { continuation.resume(throwing: NativeTransportError.closed); return }
                    guard self.writer == nil else { continuation.resume(throwing: NativeTransportError.concurrentOperation); return }
                    self.writer = continuation
                    self.output = bytes
                    self.outputOffset = 0
                    self.writeReady()
                }
            }
        } onCancel: { self.close() }
    }

    private func readReady() {
        if finisher != nil { drainReady(); return }
        guard !closed, let reader else { return }
        var data = Data(count: readSize)
        let count = data.withUnsafeMutableBytes { recv(descriptor, $0.baseAddress, $0.count, 0) }
        if count >= 0 {
            data.count = count
            self.reader = nil
            readSource?.cancel(); readSource = nil
            reader.resume(returning: NativeReceive(bytes: data, isEOF: count == 0))
        } else if errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR {
            if readSource == nil {
                let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: queue)
                leases += 1
                source.setEventHandler { [weak self] in self?.readReady() }
                source.setCancelHandler { self.releaseLease() }
                readSource = source
                source.resume()
            }
        } else { fail(NativeTransportError.system(errno)) }
    }

    private func writeReady() {
        guard !closed, let writer else { return }
        // Bound work per callback so a large write cannot monopolize the executor.
        if outputOffset < output.count {
            let count = output.withUnsafeBytes { raw in
                NativeSocket.write(descriptor, raw.baseAddress?.advanced(by: outputOffset), min(64 * 1024, raw.count - outputOffset))
            }
            if count > 0 { outputOffset += count }
            else if count == 0 { fail(NativeTransportError.closed); return }
            else if errno != EAGAIN && errno != EWOULDBLOCK && errno != EINTR {
                fail(NativeTransportError.system(errno)); return
            }
        }
        if outputOffset == output.count {
            self.writer = nil
            output = Data()
            writeSource?.cancel(); writeSource = nil
            writer.resume()
        } else if writeSource == nil {
            let source = DispatchSource.makeWriteSource(fileDescriptor: descriptor, queue: queue)
            leases += 1
            source.setEventHandler { [weak self] in self?.writeReady() }
            source.setCancelHandler { self.releaseLease() }
            writeSource = source
            source.resume()
        }
    }

    func close() { queue.async { self.fail(NativeTransportError.closed) } }

    func finish() async {
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                queue.async { [self] in
                    guard !self.closed else { continuation.resume(); return }
                    guard self.reader == nil, self.writer == nil, self.finisher == nil else {
                        self.fail(NativeTransportError.closed)
                        continuation.resume()
                        return
                    }
                    self.finisher = continuation
                    // A close with unread TCP input can discard the final protocol error via RST.
                    // Half-close writes and drain only a bounded amount, with a fixed deadline.
                    _ = shutdown(self.descriptor, Int32(SHUT_WR))
                    self.queue.asyncAfter(deadline: .now() + .milliseconds(100)) { [weak self] in
                        self?.fail(NativeTransportError.closed)
                    }
                    self.drainReady()
                }
            }
        } onCancel: { self.close() }
    }

    private func drainReady() {
        guard !closed, finisher != nil else { return }
        var bytes = [UInt8](repeating: 0, count: 16384)
        let count = bytes.withUnsafeMutableBytes { recv(descriptor, $0.baseAddress, $0.count, 0) }
        if count > 0 {
            drainedBytes += count
            guard drainedBytes < 65536 else { fail(NativeTransportError.closed); return }
            queue.async { self.drainReady() }
        } else if count < 0, errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR {
            if readSource == nil {
                let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: queue)
                leases += 1
                source.setEventHandler { [weak self] in self?.drainReady() }
                source.setCancelHandler { self.releaseLease() }
                readSource = source
                source.resume()
            }
        } else { fail(NativeTransportError.closed) }
    }

    private func fail(_ error: any Error) {
        guard !closed else { return }
        closed = true
        readSource?.cancel(); readSource = nil
        writeSource?.cancel(); writeSource = nil
        let reader = self.reader; self.reader = nil
        let writer = self.writer; self.writer = nil
        let finisher = self.finisher; self.finisher = nil
        output = Data()
        reader?.resume(throwing: error)
        writer?.resume(throwing: error)
        finisher?.resume()
        closeIfUnleased()
    }
    private func releaseLease() { leases -= 1; closeIfUnleased() }
    private func closeIfUnleased() {
        if closed, leases == 0, descriptor >= 0 { NativeSocket.close(descriptor); descriptor = -1 }
    }
}


#endif
#endif
