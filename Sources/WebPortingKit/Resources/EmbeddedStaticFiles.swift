import _Concurrency
#if !hasFeature(Embedded)
import Foundation
#endif

/// An in-memory or generated HTTP resource identified by a stable ID.
public struct EmbeddedHTTPResource<ID: Hashable & Sendable>: Sendable {
    public let id: ID
    public let mimeType: String
    public let eTag: HTTPETagSource?
    public let body: @Sendable () -> HTTPBody

    #if !hasFeature(Embedded)
    @_disfavoredOverload
    #endif
    public init(id: ID, mimeType: String, eTag: HTTPETagSource? = nil, body: @escaping @Sendable () -> HTTPBody) {
        self.id = id
        self.mimeType = mimeType
        self.eTag = eTag
        self.body = body
    }

    public init(id: ID, mimeType: String, eTag: HTTPETagSource? = nil, bytes: [UInt8]) {
        let body = HTTPBody(bytes: bytes)
        self.init(id: id, mimeType: mimeType, eTag: eTag, body: { body })
    }

    /// A closure that returns the resource bytes.
    public var bytes: @Sendable () -> [UInt8] { { body().bytes } }

    /// Creates a resource from a byte producer.
    @_disfavoredOverload
    public init(id: ID, mimeType: String, eTag: HTTPETagSource? = nil, bytes: @escaping @Sendable () -> [UInt8]) {
        self.init(id: id, mimeType: mimeType, eTag: eTag, body: { HTTPBody(bytes: bytes()) })
    }

    #if !hasFeature(Embedded)
    public var data: @Sendable () -> Data { { body().data } }

    public init(id: ID, mimeType: String, eTag: HTTPETagSource? = nil, data: @escaping @Sendable () -> Data) {
        self.init(id: id, mimeType: mimeType, eTag: eTag, body: { HTTPBody(data: data()) })
    }
    #endif
}

/// Actor-backed metadata cache. Use IDs from a finite, application-owned resource set.
public actor EmbeddedResourceMetadataStore {
    public static let shared = EmbeddedResourceMetadataStore()

    private struct Entry {
        var generatedETags: [String: HTTPETag] = [:]
        #if !hasFeature(Embedded)
        let lastModified = Date()
        #endif
    }

    // A bucket is only accessed under this actor's isolation. Using the ID type
    // as the outer key also prevents values of different types from colliding.
    private final class Bucket<ID: Hashable>: @unchecked Sendable {
        var entries: [ID: Entry] = [:]
    }

    private var buckets: [ObjectIdentifier: any Sendable] = [:]

    public init() {}

    #if !hasFeature(Embedded)
    @_disfavoredOverload
    #endif
    public final func metadata<ID: Hashable & Sendable>(
        for resourceID: ID, body: @Sendable () -> HTTPBody, eTag: HTTPETagSource?
    ) -> EmbeddedResourceMetadata {
        resolve(for: resourceID, body: body, eTag: eTag).metadata
    }

    fileprivate final func resolve<ID: Hashable & Sendable>(
        for resourceID: ID, body: @Sendable () -> HTTPBody, eTag: HTTPETagSource?
    ) -> (metadata: EmbeddedResourceMetadata, loadedBody: HTTPBody?) {
        let key = ObjectIdentifier(ID.self)
        let bucket: Bucket<ID>
        if let existing = buckets[key] as? Bucket<ID> {
            bucket = existing
        } else {
            bucket = Bucket<ID>()
            buckets[key] = bucket
        }
        var entry = bucket.entries[resourceID] ?? Entry()
        let tag: HTTPETag?
        var loadedBody: HTTPBody?
        switch eTag {
        case nil: tag = nil
        case .constant(let value): tag = value
        case .generated(let generation):
            if generation.cache, let cached = entry.generatedETags[generation.name] {
                tag = cached
            } else {
                let loaded = body()
                let generated = generation.eTag(for: loaded)
                loadedBody = loaded
                tag = generated
                if generation.cache { entry.generatedETags[generation.name] = generated }
            }
        }
        bucket.entries[resourceID] = entry
        #if hasFeature(Embedded)
        return (EmbeddedResourceMetadata(eTag: tag), loadedBody)
        #else
        return (EmbeddedResourceMetadata(lastModified: entry.lastModified, eTag: tag), loadedBody)
        #endif
    }

    /// Returns cache metadata for a byte-producing resource.
    @_disfavoredOverload
    public final func metadata<ID: Hashable & Sendable>(
        for resourceID: ID, bytes: @Sendable () -> [UInt8], eTag: HTTPETagSource?
    ) -> EmbeddedResourceMetadata {
        metadata(for: resourceID, body: { HTTPBody(bytes: bytes()) }, eTag: eTag)
    }

    #if !hasFeature(Embedded)
    public final func metadata<ID: Hashable & Sendable>(
        for resourceID: ID, data: @Sendable () -> Data, eTag: HTTPETagSource?
    ) -> EmbeddedResourceMetadata {
        metadata(for: resourceID, body: { HTTPBody(data: data()) }, eTag: eTag)
    }
    #endif
}

/// Cached metadata for an in-memory resource.
public struct EmbeddedResourceMetadata: Sendable {
    #if !hasFeature(Embedded)
    public let lastModified: Date
    #endif
    public let eTag: HTTPETag?
}

/// Serves an in-memory resource, including cache validation and conditional responses.
public func embeddedResource<ID: Hashable & Sendable>(
    request: HTTPRequest,
    resource: EmbeddedHTTPResource<ID>,
    metadataStore: EmbeddedResourceMetadataStore = .shared,
    cacheControl: String? = "public, max-age=0, must-revalidate"
) async -> HTTPResponse {
    await embeddedResource(request: request, id: resource.id, mimeType: resource.mimeType,
                           body: resource.body, metadataStore: metadataStore,
                           cacheControl: cacheControl, eTag: resource.eTag)
}

/// Serves a buffered resource from a closure.
#if !hasFeature(Embedded)
@_disfavoredOverload
#endif
public func embeddedResource<ID: Hashable & Sendable>(
    request: HTTPRequest,
    id: ID,
    mimeType: String,
    body: @escaping @Sendable () -> HTTPBody,
    metadataStore: EmbeddedResourceMetadataStore = .shared,
    cacheControl: String? = "public, max-age=0, must-revalidate",
    eTag: HTTPETagSource? = nil
) async -> HTTPResponse {
    let (metadata, loadedBody) = await metadataStore.resolve(for: id, body: body, eTag: eTag)
    #if hasFeature(Embedded)
    let validators = HTTPCacheValidators(eTag: metadata.eTag)
    #else
    let validators = HTTPCacheValidators(lastModified: HTTPLastModified(metadata.lastModified), eTag: metadata.eTag)
    #endif
    let headers = httpCacheHeaders(validators: validators, cacheControl: cacheControl)
    if isNotModified(request: request, validators: validators) {
        return HTTPResponse(status: .notModified, headers: headers)
    }
    return httpContent(type: mimeType, headers: headers, body: { loadedBody ?? body() })
}

/// Serves a resource from a byte producer.
public func embeddedResource<ID: Hashable & Sendable>(
    request: HTTPRequest,
    id: ID,
    mimeType: String,
    bytes: @escaping @Sendable () -> [UInt8],
    metadataStore: EmbeddedResourceMetadataStore = .shared,
    cacheControl: String? = "public, max-age=0, must-revalidate",
    eTag: HTTPETagSource? = nil
) async -> HTTPResponse {
    await embeddedResource(request: request, id: id, mimeType: mimeType,
                           body: { HTTPBody(bytes: bytes()) }, metadataStore: metadataStore,
                           cacheControl: cacheControl, eTag: eTag)
}

#if !hasFeature(Embedded)
/// Serves an in-memory resource using a Foundation data producer.
public func embeddedResource<ID: Hashable & Sendable>(
    request: HTTPRequest,
    id: ID,
    mimeType: String,
    data: @escaping @Sendable () -> Data,
    metadataStore: EmbeddedResourceMetadataStore = .shared,
    cacheControl: String? = "public, max-age=0, must-revalidate",
    eTag: HTTPETagSource? = nil
) async -> HTTPResponse {
    await embeddedResource(request: request, id: id, mimeType: mimeType,
                           body: { HTTPBody(data: data()) }, metadataStore: metadataStore,
                           cacheControl: cacheControl, eTag: eTag)
}
#endif
