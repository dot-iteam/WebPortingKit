#if !hasFeature(Embedded)
//
//  CacheControl.swift
//  WebPortingKit
//
//  Created by Dot iTeam on 2026-06-13.
//

import Foundation
#endif

/// Cache validators that can be attached to a response and checked against a request.
public struct HTTPCacheValidators: Sendable, Hashable {
    #if !hasFeature(Embedded)
    /// The `Last-Modified` validator for the resource, if available.
    public var lastModified: HTTPLastModified?
    #endif

    /// The `ETag` validator for the resource, if available.
    public var eTag: HTTPETag?

    #if hasFeature(Embedded)
    public init(eTag: HTTPETag? = nil) { self.eTag = eTag }
    public static func from(eTag: HTTPETag? = nil) -> HTTPCacheValidators { .init(eTag: eTag) }
    #else
    /// Creates cache validation metadata.
    ///
    /// - Parameters:
    ///   - lastModified: The resource's last-modified validator.
    ///   - eTag: The resource's entity tag validator.
    public init(lastModified: HTTPLastModified? = nil, eTag: HTTPETag? = nil) {
        self.lastModified = lastModified
        self.eTag = eTag
    }

    /// Creates cache validators from an optional `Last-Modified` and/or `ETag`.
    ///
    /// A factory alternative to ``init(lastModified:eTag:)``.
    ///
    /// - Parameters:
    ///   - lastModified: The resource's last-modified validator.
    ///   - eTag: The resource's entity tag validator.
    /// - Returns: The combined validators.
    public static func from(lastModified: HTTPLastModified? = nil, eTag: HTTPETag? = nil) -> HTTPCacheValidators {
        .init(lastModified: lastModified, eTag: eTag)
    }
    #endif
}

extension HTTPHeaders {
    /// Adds a `Cache-Control` header.
    ///
    /// - Parameter cacheControl: The header value to add.
    public mutating func add(cacheControl: String) {
        self.add(name: "cache-control", value: cacheControl)
    }

    /// Adds cache validation headers and an optional `Cache-Control` header.
    ///
    /// - Parameters:
    ///   - cacheValidators: The validators to serialize.
    ///   - cacheControl: An optional `Cache-Control` header value.
    public mutating func add(cacheValidators: HTTPCacheValidators, cacheControl: String? = nil) {
        #if !hasFeature(Embedded)
        if let lastModified = cacheValidators.lastModified {
            self.add(lastModified: lastModified)
        }
        #endif
        if let eTag = cacheValidators.eTag {
            self.add(eTag: eTag)
        }
        if let cacheControl {
            self.add(cacheControl: cacheControl)
        }
    }
}

/// Builds headers containing the supplied cache validators and optional cache policy.
///
/// - Parameters:
///   - validators: The validators to serialize.
///   - cacheControl: An optional `Cache-Control` header value.
public func httpCacheHeaders(validators: HTTPCacheValidators, cacheControl: String? = nil) -> HTTPHeaders {
    var headers = HTTPHeaders()
    headers.add(cacheValidators: validators, cacheControl: cacheControl)
    return headers
}

/// Returns whether `request` can be answered with `304 Not Modified`.
///
/// `If-None-Match` takes precedence over `If-Modified-Since`, matching HTTP cache
/// validation rules.
///
/// - Parameters:
///   - request: The incoming request containing optional conditional headers.
///   - validators: The current validators for the resource.
public func isNotModified(request: HTTPRequest, validators: HTTPCacheValidators) -> Bool {
    guard request.method == .GET || request.method == .HEAD else { return false }
    if let ifNoneMatch = request.headers.ifNoneMatch {
        if trimHTTPWhitespace(ifNoneMatch[...]) == "*" { return true }
        guard let eTag = validators.eTag else {
            return false
        }
        return request.headers.matches(ifNoneMatch: ifNoneMatch, currentETag: eTag)
    }

    #if hasFeature(Embedded)
    return false
    #else
    guard let lastModified = validators.lastModified else {
        return false
    }
    return isNotModified(request: request, lastModified: lastModified.date)
    #endif
}

/// Original spelling retained for source compatibility.
public typealias HTTPCacheValidation = HTTPCacheValidators
