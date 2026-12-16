#if os(Windows) && !hasFeature(Embedded)
import CWPKWindows
import Foundation

final class HTTPFileBodySource: @unchecked Sendable {
    private let lock = NSLock()
    private var file: OpaquePointer?
    let lastModified: Date

    init(url: URL, root: URL? = nil) throws {
        guard let path = Self.windowsPath(url), root == nil || root.flatMap(Self.windowsPath) != nil else {
            throw StaticFileOpenFailure.notFound
        }
        let rootPath = root.flatMap(Self.windowsPath) ?? []
        var modified: Int64 = 0
        var error: UInt32 = 0
        file = path.withUnsafeBufferPointer { path in
            rootPath.withUnsafeBufferPointer { root in
                wpk_win_file_open(path.baseAddress, root.isEmpty ? nil : root.baseAddress, &modified, &error)
            }
        }
        guard file != nil else {
            if error == 5 { throw CocoaError(.fileReadNoPermission) }
            if root != nil && [2, 3, 123, 267].contains(error) { throw StaticFileOpenFailure.notFound }
            if error == 2 || error == 3 { throw HTTPBodyStreamError.notRegularFile }
            throw WindowsTCPError(error)
        }
        lastModified = Date(timeIntervalSince1970: TimeInterval(modified))
    }

    deinit { close() }

    func read(upTo size: Int) throws -> HTTPBody? {
        try lock.withLock {
            guard let file else { throw CancellationError() }
            var data = Data(count: min(size, 64 * 1024))
            var count: UInt32 = 0
            let size = UInt32(data.count)
            let error = data.withUnsafeMutableBytes {
                wpk_win_file_read(file, $0.bindMemory(to: UInt8.self).baseAddress, size, &count)
            }
            guard error == 0 else { throw WindowsTCPError(error) }
            guard count > 0 else { return nil }
            data.count = Int(count)
            return HTTPBody(data: data)
        }
    }

    func close() {
        lock.withLock {
            if let file { wpk_win_file_close(file) }
            file = nil
        }
    }

    private static func windowsPath(_ url: URL) -> [UInt16]? {
        guard url.isFileURL else { return nil }
        return url.withUnsafeFileSystemRepresentation { path in
            guard let path else { return nil }
            return Array(String(cString: path).utf16) + [0]
        }
    }
}
#endif
