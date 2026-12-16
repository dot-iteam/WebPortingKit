#if !hasFeature(Embedded)
import Foundation
enum StaticFileOpenFailure: Error { case notFound }

#if os(Windows)
func openStaticFile(baseURL: URL, fileURL: URL) throws -> HTTPFileBodySource {
    try HTTPFileBodySource(url: fileURL, root: baseURL)
}
#else
#if canImport(Darwin)
import Darwin
#elseif canImport(Musl)
import Musl
#else
import Glibc
#endif

/// Walk a resolved path relative to an anchored directory descriptor. Refuse symlinks
/// at every step so replacement after resolution cannot redirect an open outside the root.
/// The configured root and its ancestors must be controlled by the application owner.
func openStaticFile(baseURL: URL, fileURL: URL) throws -> HTTPFileBodySource {
    guard isStaticFileURL(fileURL, containedIn: baseURL) else { throw StaticFileOpenFailure.notFound }
    let components = fileURL.pathComponents.dropFirst(baseURL.pathComponents.count)
    guard !components.isEmpty, components.allSatisfy(isSafeStaticFilePathComponent) else {
        throw StaticFileOpenFailure.notFound
    }
    var directory = baseURL.withUnsafeFileSystemRepresentation { path in
        path.map { open($0, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC) } ?? -1
    }
    guard directory >= 0 else { throw StaticFileOpenFailure.notFound }
    defer { close(directory) }
    for (index, component) in components.enumerated() {
        let isLast = index == components.count - 1
        let flags = O_RDONLY | O_NOFOLLOW | O_CLOEXEC | (isLast ? O_NONBLOCK : O_DIRECTORY)
        let descriptor = component.withCString { openat(directory, $0, flags) }
        guard descriptor >= 0 else {
            if errno == EACCES { throw CocoaError(.fileReadNoPermission) }
            throw StaticFileOpenFailure.notFound
        }
        if isLast {
            do { return try HTTPFileBodySource(descriptor: descriptor) }
            catch HTTPBodyStreamError.notRegularFile { throw StaticFileOpenFailure.notFound }
        }
        close(directory)
        directory = descriptor
    }
    throw StaticFileOpenFailure.notFound
}
#endif
#endif
