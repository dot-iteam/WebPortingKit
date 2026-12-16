# Bounded Streaming and Lifecycle

Consume bodies with explicit budgets and give each server run one lifecycle owner.

Streaming requires the standard backend. Both modes support deadlines. In Embedded Swift, use the same `collectBody(upTo:)` call on a buffered request. See <doc:PlatformSupport>.

## Request bodies

Network requests now arrive with a single-use ``HTTPBodyStream`` in `request.bodyStream`.
The route can start before the body finishes arriving. `request.body` is only a buffered
snapshot supplied when constructing a request manually; it is nil for network requests.

For small structured inputs, explicitly collect and decode with a limit:

```swift
struct Login: Decodable { let username: String }
app.post("login") { request in
    guard let login = try await request.getForm(Login.self, upTo: 64 * 1024) else {
        return HTTPResponse(status: .badRequest)
    }
    return json(["username": login.username])
}
```

`getForm(_:upTo:fallback:)` collects once, then selects the JSON, URL-encoded or multipart
decoder. A nil result indicates decoding failure or an unsupported content type. Collection,
I/O and cancellation errors throw; they are not turned into nil. Synchronous and asynchronous
fallback closures are supported. Multipart decoding still collects into memory under this
explicit limit; it does not yet stream individual uploaded files to disk.

Use `try await request.collectBody(upTo:)` for raw buffered bytes. To process larger bodies
incrementally, iterate the request stream instead. Copies share one consumer; creating a
second iterator after consumption starts throws `alreadyConsumed`. Concurrent reads through
copies of the same iterator throw `concurrentRead`.

```swift
app.post("count") { request in
    var count = 0
    if let stream = request.bodyStream {
        for try await chunk in stream {
            count += chunk.count
        }
    }
    let trailers = try await request.receivedTrailers()
    return json(["bytes": count, "trailerCount": trailers.count])
}
```

Trailers are available only after successful EOF. An early response may close the HTTP/1
connection rather than drain an unwanted upload. Keep irreversible application effects until
body consumption and validation succeed: a route can run before the transport discovers an
oversized or malformed later body chunk.

## Response bodies

Use buffered ``HTTPBody`` values for small responses. For a stream, return
`HTTPResponse(stream:)`. A producer receives a maximum chunk size, returns a nonempty chunk
within that budget, or nil at EOF. Empty chunks and oversized chunks are errors. The transport
requests one chunk at a time and waits for its write to flush before requesting another.

```swift
app.get("download") { _ in
    let stream = try await HTTPBodyStream.file(at: downloadURL)
    return HTTPResponse(headers: ["Content-Type": "application/octet-stream"], stream: stream)
}
```

The file source opens a regular file once, rejects pipes/devices without a blocking open,
and serializes bounded reads with descriptor cleanup. Static-file and bundle-resource helpers
now return streams too. They retain their cache and path checks. Path checking is not an
atomic sandbox: serve from trusted directories that other processes cannot mutate.

An unknown-length HTTP/1.1 response uses chunked framing; HTTP/2 uses its native framing.
HTTP/1.0 streams close the connection to delimit the body. HEAD and body-forbidden statuses
do not pull producers. A failure after response headers have been sent closes the transport;
it cannot be replaced by a second 500 response.

`response.body` and `response.bodyStream` are mutually exclusive. Set one to replace the
other. Explicitly cancel a stream you discard or stop consuming outside a server-managed
request. `cancel()` is idempotent. Producer callbacks must cooperate with Swift cancellation;
the framework cannot forcibly interrupt arbitrary application code. File cleanup waits for
an in-flight filesystem operation rather than closing a descriptor underneath a read.

## Limits and timeouts

```swift
var limits = HTTPServerLimits()
limits.maximumConnections = 128
limits.maximumRequestBodyBytes = 8 * 1024 * 1024
limits.maximumQueuedBodyBytes = 64 * 1024
limits.maximumQueuedBodyChunks = 128
limits.maximumResponseChunkBytes = 32 * 1024
limits.maximumHeaderBytes = 32 * 1024
limits.maximumHeaderCount = 100
limits.requestTimeoutSeconds = 30
limits.responseTimeoutSeconds = 60
limits.idleTimeoutSeconds = 30
limits.shutdownGracePeriodSeconds = 5
let server = HTTPServer(app: app, limits: limits)
```

Limits are validated before binding. Per-route body limits can tighten the server limit.
The standard streaming input bridge bounds both queued bytes and chunk count. It requests further reads on
consumer demand and rejects overflow rather than creating unbounded delivery tasks. Response
chunks are bounded independently of their total length. Request and response deadlines are
absolute phase deadlines, not reset by each byte of trickle traffic. Exceeding an active
deadline closes the connection and cancels its work.

These are application-level budgets, not a claim that all process memory fits one number.
OS sockets, TLS and HTTP/2 retain their own buffers, buffered values supplied by the application already
occupy memory, and simultaneous connections multiply resource usage. Each listener admits at most `limits.maximumConnections` TCP connections, with a default of 256. Native wire-codec budgets bound HTTP/1 heads and fragments; HTTP/2 header limits are advertised and checked while decoding.

## Server and connection ownership

`HTTPServer.start` runs until the listener closes. A second start while the same instance is
starting, serving or stopping throws `HTTPServerError.alreadyRunning`. Cancelling the task
awaiting start requests shutdown of that specific run. `stop()` before start is a no-op;
stop during binding waits for the late listener to be closed. A new run cannot start until
the previous run has completed cleanup. Only the run owner completes listener cleanup.

Shutdown closes admission, asks registered connections/streams to drain, then force-closes
any remaining connections after the configured grace period. HTTP/2 sends GOAWAY while active streams drain. Application tasks are cooperatively
cancelled on disconnect, timeout or forced shutdown.

Connection state stays on one executor: idle → receiving → responding → idle/closed.
The response-end transition occurs before the codec releases another pipelined request,
so asynchronous route completions cannot reorder HTTP/1 responses.

## Breaking changes

| Previous usage | New usage |
| --- | --- |
| `request.getForm(Type.self)` | `try await request.getForm(Type.self, upTo: limit)` |
| Unbounded `getForm(_:fallback:)` overloads | Bounded `getForm(_:upTo:fallback:)` overloads; buffered decoder implementation is internal. |
| Network `request.body` bytes | `request.bodyStream`, or `try await request.collectBody(upTo:)`. |
| Network `request.trailers` | `try await request.receivedTrailers()` after consuming EOF. |
| Static/bundle `response.body` bytes | `response.bodyStream`, or bounded `response.collectBody(upTo:)` outside the transport. |
| `HTTPServer(maximumBodySize:app:)` | Use `HTTPServer(app:limits:)` with `limits.maximumRequestBodyBytes`. |
| Duplicate starts silently ignored | `HTTPServerError.alreadyRunning`. |

The native default transport is documented in <doc:NativeHTTPTransport>. Validate macOS, Linux and Windows independently, and verify static linking with the matching musl SDK.
