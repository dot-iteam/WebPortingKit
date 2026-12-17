# Caching and Conditional Requests

Attach `Last-Modified`, `ETag`, and `Cache-Control` headers, then answer fresh requests with `304 Not Modified`.

Use explicit or generated ETags, Cache-Control, and whole Unix-second validators in either mode. Foundation `Date` overloads remain available in standard Swift.

```swift
let validators = HTTPCacheValidators(
    lastModified: HTTPLastModified(unixSeconds: 1_700_000_000)
)
```

## Overview

WebPortingKit exposes cache validation as value types:

- ``HTTPLastModified`` stores an HTTP-date-rounded modification time.
- ``HTTPETag`` stores an entity tag exactly as it appears in the header.
- ``HTTPCacheValidators`` groups optional `Last-Modified` and `ETag` validators.

The resource helpers use these APIs automatically: ``staticFile(request:from:pathPrefix:mimeTypes:defaultMimeType:cacheControl:)-(_,String,_,_,_,_)`` and ``bundleResource(request:in:subdirectory:pathPrefix:mimeTypes:defaultMimeType:cacheControl:)`` emit `Last-Modified` and `Cache-Control` (and answer `If-Modified-Since`); ``embeddedResource(request:resource:metadataStore:cacheControl:)`` additionally supports `ETag` validators.

## Last-Modified

HTTP dates have whole-second precision. ``HTTPLastModified`` rounds dates down before formatting.

```swift
let lastModified = HTTPLastModified(fileDate)

var headers = HTTPHeaders()
headers.add(lastModified: lastModified)
```

Use ``httpDateString(from:)`` and ``httpDate(from:)`` when manual formatting or parsing is needed.

## ETags

Use a constant ETag when the version is already known.

```swift
let validators = HTTPCacheValidators(
    lastModified: HTTPLastModified(fileDate),
    eTag: HTTPETag("\"asset-v1\"")
)
```

The static factories ``HTTPCacheValidators/from(lastModified:eTag:)``, ``HTTPLastModified/from(date:)``, and ``HTTPETag/from(value:)`` are equivalent alternatives to the initializers.

Use ``HTTPETagSource`` with embedded resources when the ETag is either fixed or generated from bytes.

```swift
let source = HTTPETagSource.generated(name: "sha256") { data in
    "\"asset-\(data.count)\""
}
```

Generated ETags can be cached per resource ID and generator name. Disable caching when the same ID can produce different bytes during a process lifetime.

```swift
let source = HTTPETagSource.generated(name: "timestamped", cache: false) { data in
    "\"dynamic-\(data.count)\""
}
```

## Building Headers

Use ``httpCacheHeaders(validators:cacheControl:)`` or `HTTPHeaders.add(cacheValidators:cacheControl:)` to serialize validators.

```swift
let headers = httpCacheHeaders(
    validators: validators,
    cacheControl: "public, max-age=60"
)
```

## Conditional Requests

Use ``isNotModified(request:validators:)`` to decide whether a response can be `304 Not Modified`.

```swift
if isNotModified(request: request, validators: validators) {
    return HTTPResponse(status: .notModified, headers: headers)
}
```

The helper returns `true` only for GET and HEAD requests. `If-None-Match` takes precedence over `If-Modified-Since`, including when the current resource has no ETag. A standalone `*` matches an existing representation without requiring an ETag; other candidates need a matching current ETag. Repeated header fields are combined, and commas inside quoted tags remain part of the tag.

Earlier cache API names used `HTTPCacheValidation` and `validation:` labels. See <doc:MigrationAndChanges> for the replacement names.

## Recommended Cache Policies

For assets that may change but should revalidate cheaply, use the default resource helper policy:

```swift
"public, max-age=0, must-revalidate"
```

For fingerprinted assets such as `/assets/app.4b825dc.css`, use a long immutable policy:

```swift
"public, max-age=31536000, immutable"
```

For user-specific or sensitive responses, avoid public cache headers and prefer explicit private or no-store policies.
