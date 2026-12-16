#if !hasFeature(Embedded)
//
//  StaticFiles.swift
//  WebPortingKit
//
//  Created by Dot iTeam on 2026-06-13.
//

import Foundation

/// Serves a filesystem file mapped from the request path.
///
/// The requested path is resolved relative to `location` after removing `pathPrefix`.
/// Unsafe path components, encoded slashes, directory traversal, directories, and
/// symlink escapes outside `location` are rejected with `404 Not Found`. File metadata
/// and content are read off the cooperative executor.
///
/// - Parameters:
///   - request: The incoming request whose URL path selects the file.
///   - location: The root directory to serve from.
///   - pathPrefix: URL path segments to strip before resolving the file path.
///   - mimeTypes: Registry used to choose the response `Content-Type`.
///   - defaultMimeType: Content type used for unknown extensions.
///   - cacheControl: Optional `Cache-Control` header value.
public func staticFile(
    request: HTTPRequest,
    from location: URL,
    pathPrefix: [String] = [],
    mimeTypes: HTTPMimeTypeRegistry = .default,
    defaultMimeType: String = "application/octet-stream",
    cacheControl: String? = "public, max-age=0, must-revalidate"
) async -> HTTPResponse {
    guard location.isFileURL,
          let relativeComponents = safeStaticFilePathComponents(for: request, removing: pathPrefix) else {
        return HTTPResponse(status: .notFound)
    }

    let baseURL = location.standardizedFileURL

    // Resolve symlinks and read the file's metadata off the event loop:
    // `resolvingSymlinksInPath()`, `fileExists`, and `attributesOfItem` all issue
    // blocking filesystem syscalls and must never run on a cooperative executor thread.
    let probe: StaticFileProbe
    do {
        probe = try await runBlockingFileIO {
            probeStaticFile(baseURL: baseURL, relativeComponents: relativeComponents)
        }
    } catch {
        return HTTPResponse(status: .internalServerError)
    }

    let resolvedFileURL: URL
    let lastModified: Date
    let source: HTTPFileBodySource
    switch probe {
    case .notFound:
        return HTTPResponse(status: .notFound)
    case .unreadable:
        return HTTPResponse(status: .internalServerError)
    case let .file(url, modificationDate, openedSource):
        resolvedFileURL = url
        lastModified = modificationDate
        source = openedSource
    }

    let validators = HTTPCacheValidators(lastModified: HTTPLastModified(lastModified))
    let headers = httpCacheHeaders(validators: validators, cacheControl: cacheControl)
    if isNotModified(request: request, validators: validators) {
        return HTTPResponse(status: .notModified, headers: headers)
    }

    let mimeType = mimeTypes.mimeType(for: resolvedFileURL, default: defaultMimeType)

    // Open only a regular file and pull bounded chunks when the transport requests them.
    let stream: HTTPBodyStream
    do {
        try Task.checkCancellation()
        stream = try HTTPBodyStream.file(source: source)
    } catch {
        return HTTPResponse(status: .internalServerError)
    }
    var response = HTTPResponse(stream: stream)
    response.headers.add(name: "content-type", value: mimeType)
    response.headers.add(contentsOf: headers)
    return response
}

/// Serves a filesystem file mapped from the request path using a string root path.
///
/// This overload converts `location` to a file URL and delegates to the URL-based
/// `staticFile` helper.
///
/// - Parameters:
///   - request: The incoming request whose URL path selects the file.
///   - location: The root directory path to serve from.
///   - pathPrefix: URL path segments to strip before resolving the file path.
///   - mimeTypes: Registry used to choose the response `Content-Type`.
///   - defaultMimeType: Content type used for unknown extensions.
///   - cacheControl: Optional `Cache-Control` header value.
public func staticFile(
    request: HTTPRequest,
    from location: String,
    pathPrefix: [String] = [],
    mimeTypes: HTTPMimeTypeRegistry = .default,
    defaultMimeType: String = "application/octet-stream",
    cacheControl: String? = "public, max-age=0, must-revalidate"
) async -> HTTPResponse {
    await staticFile(
        request: request,
        from: URL(fileURLWithPath: location),
        pathPrefix: pathPrefix,
        mimeTypes: mimeTypes,
        defaultMimeType: defaultMimeType,
        cacheControl: cacheControl
    )
}
#endif
