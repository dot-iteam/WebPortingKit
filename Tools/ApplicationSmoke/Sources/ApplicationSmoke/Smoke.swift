import _Concurrency
import WebPortingKit

@main
struct Smoke {
    static func main() async throws {
        var app = HTTPApplication()
        let marker = RequestContextKey<String>("smoke.marker")
        let assets = EmbeddedResourceMetadataStore()
        let resource = EmbeddedHTTPResource(
            id: "demo", mimeType: "text/plain",
            eTag: .generatedFromBytes(name: "demo-v1") { bytes in
                "\"\(bytes.count)\""
            },
            bytes: Array("asset".utf8)
        )
        guard let sample = HTTPRequest(target: "/api?lang=en", method: .GET), sample.query == "lang=en" else {
            preconditionFailure("Portable request target")
        }
        app.middleware { context in
            await context.request.context.set("ok")
            await context.request.context.set("shared", for: marker)
            context.response.headers.add(name: "x-application", value: "shared")
            return .next
        }
        app.get("raw") { request in
            let value = await request.context.get(marker)
            return Array((value ?? "missing").utf8)
        }
        app.endpoint("/raw-endpoint", method: .POST, maximumBodySize: 16) { request in
            try await request.collectBytes(upTo: 16)
        }
        app.get("resource") { request in
            await embeddedResource(request: request, resource: resource, metadataStore: assets)
        }
        app.get("stamp") { request in
            let validators = HTTPCacheValidators(lastModified: HTTPLastModified(unixSeconds: 1_700_000_000))
            let status: HTTPResponseStatus = isNotModified(request: request, validators: validators) ? .notModified : .ok
            return httpContent(status: status, type: .txt, headers: httpCacheHeaders(validators: validators),
                               body: { HTTPBody(string: "stamp") })
        }
        app.post("parts", maximumBodySize: 4096) { request in
            guard let part = try await request.multipartParts(upTo: 4096)?.first else {
                return HTTPResponse(status: .badRequest)
            }
            return httpContent(type: .txt, bytes: { part.bytes })
        }
        app.get("health") { request in
            let status = await request.context.get(String.self)
            return json(["status": status ?? "missing"])
        }
        app.post("echo", maximumBodySize: 4096) { request in
            let body = try await request.collectBody(upTo: 4096)
            return HTTPResponse(status: .created, body: body)
        }
        app.post("form") { request in
            let body = try await request.collectBody(upTo: 4096)
            let fields = parseFormURLValues(body.getString(at: 0, length: body.count) ?? "")
            return json(["name": fields["name"]?.first ?? ""])
        }
        app.matchGet("api") { request in
            json(["path": request.normalizedPath.last ?? ""])
        }
        app.get("api", "exact") { _ in HTTPResponse(status: .noContent) }
        app.endpoint("/cookie") { request in json(["theme": request.cookies["theme"] ?? "system"]) }
        app.put("state") { context in
            context.response.status = .accepted
        }
        app.delete("state") { _ in HTTPResponse(status: .noContent) }
        app.matchPost("events") { _ in json(["accepted": true]) }
        app.matchPut("events") { _ in HTTPResponse(status: .accepted) }
        app.matchDelete("events") { _ in HTTPResponse(status: .noContent) }
        app.get("cached") { request in
            let validators = HTTPCacheValidators(eTag: HTTPETag("\"v1\""))
            let headers = httpCacheHeaders(validators: validators, cacheControl: "no-cache")
            return HTTPResponse(status: isNotModified(request: request, validators: validators) ? .notModified : .ok,
                                headers: headers)
        }
        app.get("redirect") { _ in HTTPResponse(redirect: "/health") }
        app.notFound { _ in HTTPResponse(body: HTTPBody(string: "missing")) }
        // Exercise cancellation after the server's absolute response deadline.
        app.get("wait") { _ in
            while !Task.isCancelled { await Task.yield() }
            return HTTPResponse(status: .noContent)
        }
        var limits = HTTPServerLimits()
        limits.maximumConnections = 64
        limits.idleTimeoutSeconds = 1
        limits.requestTimeoutSeconds = 1
        limits.responseTimeoutSeconds = 1
        let server = HTTPServer(identity: .http, app: app, limits: limits)
        try await server.start(host: "127.0.0.1", port: 18803)
    }
}
