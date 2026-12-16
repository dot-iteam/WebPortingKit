#if !hasFeature(Embedded)
import Foundation

func safeStaticFilePathComponents(for request: HTTPRequest, removing pathPrefix: [String]) -> [String]? {
    let percentEncodedPath = URLComponents(url: request.url, resolvingAgainstBaseURL: false)?.percentEncodedPath ?? request.url.path
    let requestComponents = percentEncodedPath
        .split(separator: "/", omittingEmptySubsequences: true)
        .map(String.init)

    var decodedComponents: [String] = []
    decodedComponents.reserveCapacity(requestComponents.count)
    for component in requestComponents {
        guard let decoded = decodeHTTPComponent(component, plusAsSpace: false),
              isSafeStaticFilePathComponent(decoded) else {
            return nil
        }
        decodedComponents.append(decoded)
    }

    let prefix = routePathSegments(pathPrefix)
    guard decodedComponents.count >= prefix.count else {
        return nil
    }
    for index in prefix.indices {
        guard decodedComponents[index].lowercased() == prefix[index].lowercased() else {
            return nil
        }
    }

    let relativeComponents = Array(decodedComponents.dropFirst(prefix.count))
    return relativeComponents.isEmpty ? nil : relativeComponents
}
func routePathSegments(_ path: [String]) -> [String] {
    path.flatMap { segment in
        segment.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
    }
}

func isSafeStaticFilePathComponent(_ component: String) -> Bool {
    guard !component.isEmpty, component != ".", component != ".." else {
        return false
    }
    guard !component.contains("/"), !component.contains("\\") else {
        return false
    }
    #if os(Windows)
    // Reject NTFS stream selectors and Win32 path aliases.
    guard !component.contains(":"), component.last != ".", component.last != " " else { return false }
    #endif
    return component.unicodeScalars.allSatisfy { scalar in
        scalar.value >= 0x20 && scalar.value != 0x7F
    }
}

func isStaticFileURL(_ fileURL: URL, containedIn baseURL: URL) -> Bool {
    let basePath = baseURL.path.hasSuffix("/") ? String(baseURL.path.dropLast()) : baseURL.path
    // Refuse to serve when the base resolves to the filesystem root ("/"): an empty
    // prefix would match every absolute path and defeat the containment check.
    guard !basePath.isEmpty else {
        return false
    }
    let filePath = fileURL.path
    return filePath.hasPrefix(basePath + "/")
}
#endif
