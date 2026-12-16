#if !hasFeature(Embedded) && !os(Windows)
import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Musl)
import Musl
#else
import Glibc
#endif

final class HTTPFileBodySource: @unchecked Sendable {
    private let lock = NSLock()
    private var handle: FileHandle?

    let lastModified: Date

    convenience init(url: URL) throws {
        let descriptor = url.withUnsafeFileSystemRepresentation { path in
            path.map { open($0, O_RDONLY | O_NONBLOCK | O_CLOEXEC) } ?? -1
        }
        guard descriptor >= 0 else { throw CocoaError(.fileReadUnknown) }
        try self.init(descriptor: descriptor)
    }

    /// Takes ownership even when validation fails.
    init(descriptor: Int32) throws {
        var info = stat()
        guard fstat(descriptor, &info) == 0, (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG) else {
            #if canImport(Darwin)
            Darwin.close(descriptor)
            #elseif canImport(Musl)
            Musl.close(descriptor)
            #else
            Glibc.close(descriptor)
            #endif
            throw HTTPBodyStreamError.notRegularFile
        }
        #if canImport(Darwin)
        lastModified = Date(timeIntervalSince1970: TimeInterval(info.st_mtimespec.tv_sec))
        #else
        lastModified = Date(timeIntervalSince1970: TimeInterval(info.st_mtim.tv_sec))
        #endif
        handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    }
    func read(upTo size: Int) throws -> HTTPBody? {
        try lock.withLock {
            guard let handle else { throw CancellationError() }
            guard let data = try handle.read(upToCount: size), !data.isEmpty else { return nil }
            return HTTPBody(data: data)
        }
    }
    func close() {
        lock.withLock {
            try? handle?.close()
            handle = nil
        }
    }
}
#endif
