import _Concurrency
#if !hasFeature(Embedded)
import Foundation
#endif

/// A web application with a routing handler.
public struct HTTPApplication<RoutingHandler: HTTPRoutingHandler>: Sendable {
    /// The routing handler used to process requests.
    public var handler: RoutingHandler

    /// Filters thrown route and middleware errors before returning their details.
    public var errorFilter = HTTPErrorFilter()

    /// Creates an application with a custom routing handler.
    public init(handler: RoutingHandler) {
        self.handler = handler
    }
}

extension HTTPApplication where RoutingHandler == DefaultHTTPRoutingHandler {
    /// Creates an application using ``DefaultHTTPRoutingHandler``.
    public init() {
        self.init(handler: DefaultHTTPRoutingHandler())
    }

    /// Registers middleware that runs before route handlers.
    public mutating func middleware(_ middleware: HTTPMiddleware) {
        handler.middleware(middleware)
    }

    /// Registers closure middleware that runs before route handlers.
    public mutating func middleware(_ middleware: @escaping HTTPMiddlewareClosure) {
        handler.middleware(HTTPMiddlewareClosureWrapper(closure: middleware))
    }

    /// Registers a handler for unmatched requests.
    public mutating func notFound(_ route: HTTPRequestHandler) {
        handler.notFound(route)
    }

    /// Registers a context-mutating closure for unmatched requests.
    public mutating func notFound(_ route: @escaping HTTPRequestHandlerClosure) {
        handler.notFound(HTTPRequestHandlerClosureWrapper(closure: route))
    }

    /// Registers a response-returning closure for unmatched requests.
    public mutating func notFound(_ route: @escaping HTTPRequestHandlerRouterClosure) {
        handler.notFound(HTTPRequestHandlerRouterClosureWrapper(closure: route))
    }

    /// Registers a body-returning closure for unmatched requests.
    public mutating func notFound(_ route: @escaping HTTPRequestHandlerBodyRouteClosure) {
        handler.notFound(route)
    }

    /// Registers a byte-array-returning closure for unmatched requests.
    public mutating func notFound(_ route: @escaping HTTPRequestHandlerBytesRouteClosure) {
        handler.notFound(route)
    }

    #if !hasFeature(Embedded)
    /// Registers a data-returning closure for unmatched requests.
    public mutating func notFound(_ route: @escaping HTTPRequestHandlerDataRouteClosure) {
        handler.notFound(HTTPRequestHandlerDataRouteClosureWrapper(closure: route))
    }
    #endif

    /// Registers an exact route for `method` and `path`.
    public mutating func method(method: HTTPMethod, _ path: String..., maximumBodySize: Int? = nil, route: HTTPRequestHandler) {
        handler.method(method: method, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    /// Registers a prefix route for `method` and `path`.
    public mutating func matchMethod(method: HTTPMethod, _ path: String..., maximumBodySize: Int? = nil, route: HTTPRequestHandler) {
        handler.matchMethod(method: method, path: path, maximumBodySize: maximumBodySize, route: route)
    }
    /// Registers a context-mutating closure for an arbitrary HTTP method.
    public mutating func method(method: HTTPMethod, _ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerClosure) {
        handler.method(method: method, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    /// Registers a response-returning closure for an arbitrary HTTP method.
    public mutating func method(method: HTTPMethod, _ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerRouterClosure) {
        handler.method(method: method, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    /// Registers a body-returning closure for an arbitrary HTTP method.
    public mutating func method(method: HTTPMethod, _ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerBodyRouteClosure) {
        handler.method(method: method, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    /// Registers a byte-array-returning closure for an arbitrary HTTP method.
    public mutating func method(method: HTTPMethod, _ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerBytesRouteClosure) {
        handler.method(method: method, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    #if !hasFeature(Embedded)
    /// Registers a data-returning closure for an arbitrary HTTP method.
    public mutating func method(method: HTTPMethod, _ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerDataRouteClosure) {
        handler.method(method: method, path: path, maximumBodySize: maximumBodySize, route: route)
    }
    #endif

    /// Registers a context-mutating closure for an arbitrary HTTP method.
    public mutating func matchMethod(method: HTTPMethod, _ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerClosure) {
        handler.matchMethod(method: method, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    /// Registers a response-returning closure for an arbitrary HTTP method.
    public mutating func matchMethod(method: HTTPMethod, _ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerRouterClosure) {
        handler.matchMethod(method: method, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    /// Registers a body-returning closure for an arbitrary HTTP method.
    public mutating func matchMethod(method: HTTPMethod, _ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerBodyRouteClosure) {
        handler.matchMethod(method: method, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    /// Registers a byte-array-returning closure for an arbitrary HTTP method.
    public mutating func matchMethod(method: HTTPMethod, _ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerBytesRouteClosure) {
        handler.matchMethod(method: method, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    #if !hasFeature(Embedded)
    /// Registers a data-returning closure for an arbitrary HTTP method.
    public mutating func matchMethod(method: HTTPMethod, _ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerDataRouteClosure) {
        handler.matchMethod(method: method, path: path, maximumBodySize: maximumBodySize, route: route)
    }
    #endif

    /// Registers an exact `GET` route using a handler value.
    public mutating func get(_ path: String..., maximumBodySize: Int? = nil, route: HTTPRequestHandler) {
        handler.method(method: .GET, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    /// Registers an exact `GET` route using a context-mutating closure.
    public mutating func get(_ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerClosure) {
        handler.method(method: .GET, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    /// Registers an exact `GET` route using a response-returning closure.
    public mutating func get(_ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerRouterClosure) {
        handler.method(method: .GET, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    /// Registers an exact `GET` route using a body-returning closure.
    public mutating func get(_ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerBodyRouteClosure) {
        handler.method(method: .GET, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    /// Registers an exact `GET` route using a byte-array-returning closure.
    public mutating func get(_ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerBytesRouteClosure) {
        handler.method(method: .GET, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    #if !hasFeature(Embedded)
    /// Registers an exact `GET` route using a data-returning closure.
    public mutating func get(_ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerDataRouteClosure) {
        handler.method(method: .GET, path: path, maximumBodySize: maximumBodySize, route: route)
    }
    #endif

    /// Registers an exact `POST` route using a handler value.
    public mutating func post(_ path: String..., maximumBodySize: Int? = nil, route: HTTPRequestHandler) {
        handler.method(method: .POST, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    /// Registers an exact `POST` route using a context-mutating closure.
    public mutating func post(_ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerClosure) {
        handler.method(method: .POST, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    /// Registers an exact `POST` route using a response-returning closure.
    public mutating func post(_ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerRouterClosure) {
        handler.method(method: .POST, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    /// Registers an exact `POST` route using a body-returning closure.
    public mutating func post(_ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerBodyRouteClosure) {
        handler.method(method: .POST, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    /// Registers an exact `POST` route using a byte-array-returning closure.
    public mutating func post(_ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerBytesRouteClosure) {
        handler.method(method: .POST, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    #if !hasFeature(Embedded)
    /// Registers an exact `POST` route using a data-returning closure.
    public mutating func post(_ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerDataRouteClosure) {
        handler.method(method: .POST, path: path, maximumBodySize: maximumBodySize, route: route)
    }
    #endif

    /// Registers an exact `PUT` route using a handler value.
    public mutating func put(_ path: String..., maximumBodySize: Int? = nil, route: HTTPRequestHandler) {
        handler.method(method: .PUT, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    /// Registers an exact `PUT` route using a context-mutating closure.
    public mutating func put(_ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerClosure) {
        handler.method(method: .PUT, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    /// Registers an exact `PUT` route using a response-returning closure.
    public mutating func put(_ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerRouterClosure) {
        handler.method(method: .PUT, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    /// Registers an exact `PUT` route using a body-returning closure.
    public mutating func put(_ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerBodyRouteClosure) {
        handler.method(method: .PUT, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    /// Registers an exact `PUT` route using a byte-array-returning closure.
    public mutating func put(_ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerBytesRouteClosure) {
        handler.method(method: .PUT, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    #if !hasFeature(Embedded)
    /// Registers an exact `PUT` route using a data-returning closure.
    public mutating func put(_ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerDataRouteClosure) {
        handler.method(method: .PUT, path: path, maximumBodySize: maximumBodySize, route: route)
    }
    #endif

    /// Registers an exact `DELETE` route using a handler value.
    public mutating func delete(_ path: String..., maximumBodySize: Int? = nil, route: HTTPRequestHandler) {
        handler.method(method: .DELETE, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    /// Registers an exact `DELETE` route using a context-mutating closure.
    public mutating func delete(_ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerClosure) {
        handler.method(method: .DELETE, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    /// Registers an exact `DELETE` route using a response-returning closure.
    public mutating func delete(_ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerRouterClosure) {
        handler.method(method: .DELETE, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    /// Registers an exact `DELETE` route using a body-returning closure.
    public mutating func delete(_ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerBodyRouteClosure) {
        handler.method(method: .DELETE, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    /// Registers an exact `DELETE` route using a byte-array-returning closure.
    public mutating func delete(_ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerBytesRouteClosure) {
        handler.method(method: .DELETE, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    #if !hasFeature(Embedded)
    /// Registers an exact `DELETE` route using a data-returning closure.
    public mutating func delete(_ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerDataRouteClosure) {
        handler.method(method: .DELETE, path: path, maximumBodySize: maximumBodySize, route: route)
    }
    #endif
    /// Registers a prefix `GET` route using a handler value.
    public mutating func matchGet(_ path: String..., maximumBodySize: Int? = nil, route: HTTPRequestHandler) {
        handler.matchMethod(method: .GET, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    /// Registers a prefix `GET` route using a context-mutating closure.
    public mutating func matchGet(_ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerClosure) {
        handler.matchMethod(method: .GET, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    /// Registers a prefix `GET` route using a response-returning closure.
    public mutating func matchGet(_ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerRouterClosure) {
        handler.matchMethod(method: .GET, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    /// Registers a prefix `GET` route using a body-returning closure.
    public mutating func matchGet(_ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerBodyRouteClosure) {
        handler.matchMethod(method: .GET, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    /// Registers a prefix `GET` route using a byte-array-returning closure.
    public mutating func matchGet(_ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerBytesRouteClosure) {
        handler.matchMethod(method: .GET, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    #if !hasFeature(Embedded)
    /// Registers a prefix `GET` route using a data-returning closure.
    public mutating func matchGet(_ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerDataRouteClosure) {
        handler.matchMethod(method: .GET, path: path, maximumBodySize: maximumBodySize, route: route)
    }
    #endif

    #if !hasFeature(Embedded)
    /// Registers a prefix `GET` route that serves static files from a URL root.
    public mutating func staticFiles(
        _ path: String...,
        location: URL,
        mimeTypes: HTTPMimeTypeRegistry = .default,
        defaultMimeType: String = "application/octet-stream",
        cacheControl: String? = "public, max-age=0, must-revalidate"
    ) {
        handler.staticFiles(path: path, location: location, mimeTypes: mimeTypes, defaultMimeType: defaultMimeType, cacheControl: cacheControl)
    }

    /// Registers a prefix `GET` route that serves static files from a filesystem path.
    public mutating func staticFiles(
        _ path: String...,
        location: String,
        mimeTypes: HTTPMimeTypeRegistry = .default,
        defaultMimeType: String = "application/octet-stream",
        cacheControl: String? = "public, max-age=0, must-revalidate"
    ) {
        handler.staticFiles(path: path, location: location, mimeTypes: mimeTypes, defaultMimeType: defaultMimeType, cacheControl: cacheControl)
    }
    #endif

    /// Registers a prefix `POST` route using a handler value.
    public mutating func matchPost(_ path: String..., maximumBodySize: Int? = nil, route: HTTPRequestHandler) {
        handler.matchMethod(method: .POST, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    /// Registers a prefix `POST` route using a context-mutating closure.
    public mutating func matchPost(_ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerClosure) {
        handler.matchMethod(method: .POST, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    /// Registers a prefix `POST` route using a response-returning closure.
    public mutating func matchPost(_ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerRouterClosure) {
        handler.matchMethod(method: .POST, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    /// Registers a prefix `POST` route using a body-returning closure.
    public mutating func matchPost(_ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerBodyRouteClosure) {
        handler.matchMethod(method: .POST, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    /// Registers a prefix `POST` route using a byte-array-returning closure.
    public mutating func matchPost(_ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerBytesRouteClosure) {
        handler.matchMethod(method: .POST, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    #if !hasFeature(Embedded)
    /// Registers a prefix `POST` route using a data-returning closure.
    public mutating func matchPost(_ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerDataRouteClosure) {
        handler.matchMethod(method: .POST, path: path, maximumBodySize: maximumBodySize, route: route)
    }
    #endif
    /// Registers a prefix `PUT` route using a handler value.
    public mutating func matchPut(_ path: String..., maximumBodySize: Int? = nil, route: HTTPRequestHandler) {
        handler.matchMethod(method: .PUT, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    /// Registers a prefix `PUT` route using a context-mutating closure.
    public mutating func matchPut(_ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerClosure) {
        handler.matchMethod(method: .PUT, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    /// Registers a prefix `PUT` route using a response-returning closure.
    public mutating func matchPut(_ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerRouterClosure) {
        handler.matchMethod(method: .PUT, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    /// Registers a prefix `PUT` route using a body-returning closure.
    public mutating func matchPut(_ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerBodyRouteClosure) {
        handler.matchMethod(method: .PUT, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    /// Registers a prefix `PUT` route using a byte-array-returning closure.
    public mutating func matchPut(_ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerBytesRouteClosure) {
        handler.matchMethod(method: .PUT, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    #if !hasFeature(Embedded)
    /// Registers a prefix `PUT` route using a data-returning closure.
    public mutating func matchPut(_ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerDataRouteClosure) {
        handler.matchMethod(method: .PUT, path: path, maximumBodySize: maximumBodySize, route: route)
    }
    #endif

    /// Registers a prefix `DELETE` route using a handler value.
    public mutating func matchDelete(_ path: String..., maximumBodySize: Int? = nil, route: HTTPRequestHandler) {
        handler.matchMethod(method: .DELETE, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    /// Registers a prefix `DELETE` route using a context-mutating closure.
    public mutating func matchDelete(_ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerClosure) {
        handler.matchMethod(method: .DELETE, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    /// Registers a prefix `DELETE` route using a response-returning closure.
    public mutating func matchDelete(_ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerRouterClosure) {
        handler.matchMethod(method: .DELETE, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    /// Registers a prefix `DELETE` route using a body-returning closure.
    public mutating func matchDelete(_ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerBodyRouteClosure) {
        handler.matchMethod(method: .DELETE, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    /// Registers a prefix `DELETE` route using a byte-array-returning closure.
    public mutating func matchDelete(_ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerBytesRouteClosure) {
        handler.matchMethod(method: .DELETE, path: path, maximumBodySize: maximumBodySize, route: route)
    }

    #if !hasFeature(Embedded)
    /// Registers a prefix `DELETE` route using a data-returning closure.
    public mutating func matchDelete(_ path: String..., maximumBodySize: Int? = nil, route: @escaping HTTPRequestHandlerDataRouteClosure) {
        handler.matchMethod(method: .DELETE, path: path, maximumBodySize: maximumBodySize, route: route)
    }
    #endif
}
