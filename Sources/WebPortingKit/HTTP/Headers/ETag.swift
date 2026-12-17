//
//  ETag.swift
//  WebPortingKit
//
//  Created by Dot iTeam on 2026-06-13.
//

#if !hasFeature(Embedded)
import Foundation
#endif

/// An HTTP entity tag value.
///
/// The value is stored exactly as it should appear in an `ETag` header, including
/// quotes or a weak validator prefix when those are desired.
public struct HTTPETag: RawRepresentable, Hashable, Sendable {
    /// The serialized entity tag value.
    public let rawValue: String

    /// Creates an entity tag from a raw header value.
    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    /// Creates an entity tag from a raw header value.
    public init(_ rawValue: String) {
        self.rawValue = rawValue
    }

    /// Creates an entity tag from a raw header value.
    ///
    /// A factory alternative to ``init(_:)``.
    ///
    /// - Parameter value: The raw `ETag` header value, including quotes.
    /// - Returns: The entity tag.
    public static func from(value: String) -> HTTPETag {
        .init(rawValue: value)
    }
}

/// A named ETag generator for embedded resources.
///
/// The generator name is used as part of the cache key when generated ETags are
/// cached by ``EmbeddedResourceMetadataStore``.
public struct HTTPETagGeneration: Sendable {
    /// The stable identity of this generator.
    public let name: String

    /// Whether generated values should be cached per resource.
    public let cache: Bool

    private let generateETag: @Sendable (HTTPBody) -> HTTPETag

    /// Creates a named generator from buffered resource bytes.
    #if !hasFeature(Embedded)
    @_disfavoredOverload
    #endif
    public init(name: String, cache: Bool = true, bodyGenerator: @escaping @Sendable (HTTPBody) -> HTTPETag) {
        precondition(!name.isEmpty, "HTTP ETag generation name must not be empty")
        self.name = name
        self.cache = cache
        self.generateETag = bodyGenerator
    }

    /// Creates a named generator from a byte array.
    @_disfavoredOverload
    public init(name: String, cache: Bool = true, byteGenerator: @escaping @Sendable ([UInt8]) -> HTTPETag) {
        self.init(name: name, cache: cache, bodyGenerator: { byteGenerator($0.bytes) })
    }

    /// Computes an ETag for a byte array.
    public func eTag(for bytes: [UInt8]) -> HTTPETag { eTag(for: HTTPBody(bytes: bytes)) }

    /// Computes an ETag for a buffered body.
    public func eTag(for body: HTTPBody) -> HTTPETag { generateETag(body) }

    #if !hasFeature(Embedded)
    /// Creates a named generator from Foundation data.
    public init(name: String, cache: Bool = true, generateETag: @escaping @Sendable (Data) -> HTTPETag) {
        self.init(name: name, cache: cache, bodyGenerator: { generateETag($0.data) })
    }

    /// Computes an ETag for Foundation data.
    public func eTag(for data: Data) -> HTTPETag { eTag(for: HTTPBody(data: data)) }
    #endif
}

/// Describes where an ETag for a resource should come from.
public enum HTTPETagSource: Sendable {
    /// A fixed ETag value that does not require reading resource data.
    case constant(HTTPETag)

    /// An ETag generated from resource data.
    case generated(HTTPETagGeneration)

    /// Creates a constant ETag source from a raw header value.
    public static func constant(_ value: String) -> HTTPETagSource {
        .constant(HTTPETag(value))
    }

    /// Creates a source that computes a raw ETag from a byte array.
    public static func generatedFromBytes(
        name: String, cache: Bool = true, generateETag: @escaping @Sendable ([UInt8]) -> String
    ) -> HTTPETagSource {
        .generated(HTTPETagGeneration(name: name, cache: cache, byteGenerator: { HTTPETag(generateETag($0)) }))
    }

    /// Returns the ETag for a byte array.
    public func eTag(for bytes: [UInt8]) -> HTTPETag { eTag(for: HTTPBody(bytes: bytes)) }

    /// Creates a source that computes a raw ETag from a buffered body.
    public static func generatedFromBody(
        name: String, cache: Bool = true, generateETag: @escaping @Sendable (HTTPBody) -> String
    ) -> HTTPETagSource {
        .generated(HTTPETagGeneration(name: name, cache: cache, bodyGenerator: { HTTPETag(generateETag($0)) }))
    }

    #if !hasFeature(Embedded)
    /// Creates a generated ETag source that returns raw string values.
    ///
    /// - Parameters:
    ///   - name: A non-empty stable generator name.
    ///   - cache: Whether generated values should be cached per resource.
    ///   - generateETag: Closure that computes a raw ETag string from resource data.
    public static func generated(
        name: String,
        cache: Bool = true,
        generateETag: @escaping @Sendable (Data) -> String
    ) -> HTTPETagSource {
        .generated(
            HTTPETagGeneration(name: name, cache: cache) { data in
                HTTPETag(generateETag(data))
            }
        )
    }

    #endif

    /// The cache identity used for generated ETags, or `nil` for constant ETags.
    public var cacheIdentity: String? {
        switch self {
        case .constant:
            nil
        case .generated(let generation):
            generation.name
        }
    }

    /// Whether generated ETags should be cached per resource.
    public var shouldCacheGeneratedValue: Bool {
        switch self {
        case .constant:
            false
        case .generated(let generation):
            generation.cache
        }
    }

    #if !hasFeature(Embedded)
    /// Returns the ETag for Foundation data.
    public func eTag(for data: Data) -> HTTPETag { eTag(for: HTTPBody(data: data)) }
    #endif

    /// Returns the ETag for a buffered body.
    public func eTag(for body: HTTPBody) -> HTTPETag {
        switch self {
        case .constant(let eTag):
            eTag
        case .generated(let generation):
            generation.eTag(for: body)
        }
    }
}

extension HTTPHeaders {
    /// Adds an `ETag` header.
    public mutating func add(eTag: HTTPETag) {
        self.add(name: "etag", value: eTag.rawValue)
    }

    /// The raw `If-None-Match` request header value, if present.
    public var ifNoneMatch: String? {
        let values = self["if-none-match"]
        return values.isEmpty ? nil : values.joined(separator: ",")
    }

    /// Returns whether an `If-None-Match` header matches `currentETag`.
    ///
    /// Multiple candidates are comma-separated. A candidate of `*` matches any
    /// current ETag. Weak prefixes are ignored for this comparison.
    ///
    /// - Parameters:
    ///   - value: The raw `If-None-Match` header value.
    ///   - currentETag: The resource's current ETag.
    public func matches(ifNoneMatch value: String, currentETag: HTTPETag) -> Bool {
        // Commas are legal inside the opaque quoted tag.
        var quoted = false
        let candidates = value.split { character in
            if character == "\"" { quoted.toggle() }
            return character == "," && !quoted
        }
        guard !quoted else { return false }
        return candidates.contains { candidate in
            let tag = trimHTTPWhitespace(candidate)
            return tag == "*" || normalizedHTTPETag(tag) == normalizedHTTPETag(currentETag.rawValue)
        }
    }
}

private func normalizedHTTPETag(_ value: String) -> String {
    value.hasPrefix("W/") ? String(value.dropFirst(2)) : value
}
