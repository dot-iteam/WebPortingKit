#if os(Windows) && !hasFeature(Embedded)
import Foundation

extension TCPConnection: NativeConnection {
    func receive(maximumBytes: Int) async throws -> NativeReceive {
        let body = try await read(maximumBytes: maximumBytes)
        return NativeReceive(bytes: body?.data ?? Data(), isEOF: body == nil)
    }

    func send(_ bytes: Data) async throws { try await write(HTTPBody(data: bytes)) }
    func close() { shutdown() }
}

final class WindowsNativeListener: NativeListener, @unchecked Sendable {
    private let lock = NSLock()
    private let tls: SchannelIdentity?
    private var listener: TCPListener?
    private var work: Task<Void, Never>?
    private var closed = false

    init(tls: SchannelIdentity? = nil) { self.tls = tls }

    func start(host: String, port: Int,
               accept: @escaping @Sendable (any NativeConnection) -> Void,
               failed: @escaping @Sendable (any Error) -> Void) async throws -> Int {
        try lock.withLock {
            guard !closed, listener == nil, let port = UInt16(exactly: port) else {
                throw HTTPServerError.invalidConfiguration
            }
            let listener = try TCPListener(host: host, port: port)
            self.listener = listener
            let tls = self.tls
            self.work = Task {
                while !Task.isCancelled {
                    let socket: TCPConnection
                    do { socket = try await listener.accept() }
                    catch {
                        if !Task.isCancelled { failed(error) }
                        return
                    }
                    if Task.isCancelled { socket.shutdown(); return }
                    if let tls {
                        do { accept(try SchannelConnection(socket: socket, identity: tls)) }
                        catch { socket.shutdown() }
                    } else {
                        accept(socket)
                    }
                }
            }
            return Int(listener.port)
        }
    }

    func close() {
        lock.withLock {
            closed = true
            work?.cancel()
            listener?.close()
        }
    }

    func waitUntilClosed() async {
        let work = lock.withLock { self.work }
        await work?.value
    }
}
#endif
