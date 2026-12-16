#if !hasFeature(Embedded)
import Foundation

/// Outcome of resolving and stat-ing a candidate static file on disk.
enum StaticFileProbe {
    /// The path does not exist, is a directory, or escapes the served directory.
    case notFound
    /// The file exists but its metadata could not be read (a server-side error).
    case unreadable
    /// The file exists and is readable, with its resolved URL and modification date.
    case file(url: URL, lastModified: Date, source: HTTPFileBodySource)
}

/// Resolves `relativeComponents` against `baseURL`, confirms the result stays
/// inside the served directory (after following symlinks), and reads its metadata.
///
/// - Important: Performs blocking filesystem syscalls; invoke off the event loop.
func probeStaticFile(baseURL: URL, relativeComponents: [String]) -> StaticFileProbe {
    var fileURL = baseURL
    for component in relativeComponents {
        fileURL.appendPathComponent(component, isDirectory: false)
    }

    let resolvedBaseURL = baseURL.resolvingSymlinksInPath()
    let resolvedFileURL = fileURL.standardizedFileURL.resolvingSymlinksInPath()
    guard isStaticFileURL(resolvedFileURL, containedIn: resolvedBaseURL) else {
        return .notFound
    }

    do {
        let source = try openStaticFile(baseURL: resolvedBaseURL, fileURL: resolvedFileURL)
        return .file(url: resolvedFileURL, lastModified: source.lastModified, source: source)
    } catch StaticFileOpenFailure.notFound {
        return .notFound
    } catch {
        return .unreadable
    }
}
#endif
