# Best Practices

Build WebPortingKit services that are predictable, safe, and easy to test.

The typed decoding and file examples use standard Swift. For buffered handlers that also run in Embedded Swift, see <doc:GettingStarted>.

## Keep Route Boundaries Small

Prefer small route closures that validate input, call domain code, and build a response. Move business logic outside route closures so it can be unit tested without a server.

```swift
app.post("orders") { request in
    guard let input = try await request.getForm(CreateOrder.self, upTo: 1_048_576) else {
        return HTTPResponse(status: .badRequest)
    }

    let order = try await orders.create(input)
    return json(order, status: .created)
}
```

## Use Typed Decoding

Prefer ``HTTPRequest/getForm(_:upTo:fallback:)-8blc6`` over manual string parsing. Typed decoding keeps string fields as strings and only parses scalars when the destination property asks for a scalar.

```swift
struct ProfileForm: Decodable {
    let zipCode: String
    let age: Int
}
```

## Decode Files Into the Model

For multipart requests, ``HTTPRequest/getForm(_:upTo:fallback:)-8blc6`` decodes uploaded files directly into the model — declare a property as `Data`, ``MultipartFile``, `[Data]`, or `[MultipartFile]`, and scalar properties for text fields. This keeps one model per request.

When you need the parts without going through a request, build a ``MultipartFormDecoding`` from a ``MultipartFormStream`` or a list of ``MultipartFile`` values.

## Set Body Limits

Set a server-wide maximum body size and lower per-route limits for endpoints that do not need large uploads.

```swift
var app = HTTPApplication(handler: DefaultHTTPRoutingHandler(maximumBodySize: 16 * 1024 * 1024))
app.post("profile", maximumBodySize: 64 * 1024) { request in
    HTTPResponse(status: .ok)
}
```

## Serve Files Through Helpers

Use ``staticFile(request:from:pathPrefix:mimeTypes:defaultMimeType:cacheControl:)-(_,String,_,_,_,_)`` and bundle resource helpers instead of hand-building file paths from request URLs. The helpers reject directory traversal, encoded slash components, directory responses, and symlink escapes.

## Do Blocking Work Off the Event Loop

The built-in static file helper reads metadata and bytes off the event loop. Follow the same rule in custom routes. If work blocks on disk, CPU-heavy operations, or external processes, move it away from connection processing and cooperative executor threads.

## Use Cache Validators

For assets and generated resources, attach validators and handle conditional requests. This reduces bandwidth and avoids unnecessary work.

```swift
let validators = HTTPCacheValidators(
    lastModified: HTTPLastModified(lastModifiedDate),
    eTag: HTTPETag("\"asset-v1\"")
)
let headers = httpCacheHeaders(validators: validators, cacheControl: "public, max-age=0, must-revalidate")

if isNotModified(request: request, validators: validators) {
    return HTTPResponse(status: .notModified, headers: headers)
}
```

## Avoid Unsafe Cookie Values

Use ``ResponseCookie`` and ``CookieOption`` instead of writing `Set-Cookie` by hand. The helper validates names, values, and option values before adding a header.

## Prefer Explicit Redirect Statuses

Use `.seeOther` after successful form submissions, `.temporaryRedirect` when preserving the method matters, and `.permanentRedirect` only when clients and caches should remember the target.

```swift
return HTTPResponse(redirect: "/orders/42", status: .seeOther)
```

## Choose TLS Mode Deliberately

Use ``HTTPSProtocolMode/negotiated1to2`` for most HTTPS deployments. Use fixed HTTP/1.1 or HTTP/2 modes only when client compatibility or infrastructure requires it.

## Test Route Behavior Without a Socket

Most route behavior can be tested by building an ``HTTPContext`` and invoking ``HTTPRoutingHandler/routeWithDecision(context:)``. Reserve integration tests for server startup, TLS, protocol negotiation, and channel behavior.

## Keep Public APIs Documented

When adding a public type, function, property, or overload, add a concise symbol comment and a usage-level example in the relevant DocC article when the API creates a new workflow.

## Classify Client-Visible Errors

Use ``HTTPPublicError`` for a deliberate client-facing message and ``HTTPSensitiveError`` for errors whose details must remain hidden. Configure ``HTTPApplication/errorFilter`` before constructing the server. Block rules override allow rules, including in debug builds; explicit allow rules also apply in release builds. See <doc:ErrorFiltering>.

## Know the File-Serving Boundary

Serve regular files from trusted, read-only directories. The helpers check path containment but do not yet eliminate races caused by a local process changing symlinks between checking and opening a file. File responses are pulled in bounded chunks. Multipart decoding still collects within the explicit caller limit.
