//
//  HTTPApplication.swift
//  WebPortingKit
//
//  Created by Dot iTeam on 2026-05-29.
//

import _Concurrency
#if !hasFeature(Embedded)
import Foundation
#endif
/// Closure route handler that mutates an ``HTTPContext`` in place.
public typealias HTTPRequestHandlerClosure = @Sendable (inout HTTPContext) async throws -> ()

/// Closure route handler that returns a complete ``HTTPResponse`` for a request.
public typealias HTTPRequestHandlerRouterClosure = @Sendable (HTTPRequest) async throws -> HTTPResponse

#if !hasFeature(Embedded)
/// Closure route handler that returns response bytes for a request.
public typealias HTTPRequestHandlerDataRouteClosure = @Sendable (HTTPRequest) async throws -> Data

#endif
/// Closure middleware that can continue, respond, or drop a request.
public typealias HTTPMiddlewareClosure = @Sendable (inout HTTPContext) async throws -> HTTPMiddlewareDecision

#if !hasFeature(Embedded)
extension Data {
    /// Wraps data in a `200 OK` response with a `Content-Type` header.
    public func http(type: String = "application/octet-stream") -> HTTPResponse {
        return HTTPResponse(status: .ok, headers: HTTPHeaders([("content-type", type)]), body: tryGetHTTPBody(
            data: self))
    }
    /// Wraps data in a `200 OK` response with a `Content-Type` header.
    public func http(type: HTTPMimeType) -> HTTPResponse {
        return HTTPResponse(status: .ok, headers: HTTPHeaders([("content-type", type.contentType)]), body: tryGetHTTPBody(
            data: self))
    }
    
}
#endif
/// A route handler that mutates an HTTP context.
public protocol HTTPRequestHandler: Sendable {
    /// Handles a request by reading and mutating `context`.
    func route(context: inout HTTPContext) async throws
}

/// Routing result returned by a routing handler.
public enum HTTPRoutingDecision: Sendable {
    /// Send the response currently stored in the context.
    case respond

    /// Close the connection without sending a response.
    case drop
}

/// A request router that decides how a completed request should finish.
public protocol HTTPRoutingHandler: HTTPBodyLimitProviding {
    /// Routes the request in `context` and returns the final routing decision.
    func routeWithDecision(context: inout HTTPContext) async throws -> HTTPRoutingDecision
}

extension HTTPRoutingHandler {
    /// Custom routers may rely solely on the server limit.
    public func maximumBodySize(for head: HTTPRequestHead) -> Int? { nil }
}

/// Middleware routing decision.
public enum HTTPMiddlewareDecision: Sendable {
    /// Continue to the next middleware or route handler.
    case next

    /// Stop routing and send the response currently stored in the context.
    case respond

    /// Stop routing and close the connection without sending a response.
    case drop
}

/// Middleware that can inspect and mutate a request context before a route runs.
public protocol HTTPMiddleware : Sendable {
    /// Processes `context` and chooses how routing continues.
    func route(context: inout HTTPContext) async throws -> HTTPMiddlewareDecision
}

/// Provides request-body limits for route lookup.
public protocol HTTPBodyLimitProviding: Sendable {
    /// Returns a maximum body size for `head`, or `nil` to use the server default.
    func maximumBodySize(for head: HTTPRequestHead) -> Int?
}
/// Adapts an ``HTTPRequestHandlerClosure`` to ``HTTPRequestHandler``.
public struct HTTPRequestHandlerClosureWrapper : HTTPRequestHandler {
    /// The wrapped route closure.
    public let closure: HTTPRequestHandlerClosure

    /// Creates a wrapper around `closure`.
    public init(closure: @escaping HTTPRequestHandlerClosure) {
        self.closure = closure
    }

    /// Invokes the wrapped closure.
    public func route(context: inout HTTPContext) async throws {
        try await closure(&context)
    }
}
/// Adapts an ``HTTPRequestHandlerRouterClosure`` to ``HTTPRequestHandler``.
public struct HTTPRequestHandlerRouterClosureWrapper : HTTPRequestHandler {
    /// The wrapped response-producing route closure.
    public let closure: HTTPRequestHandlerRouterClosure

    /// Creates a wrapper around `closure`.
    public init(closure: @escaping HTTPRequestHandlerRouterClosure) {
        self.closure = closure
    }

    /// Invokes the wrapped closure and merges its response into `context`.
    public func route(context: inout HTTPContext) async throws {
        let response = try await closure(context.request)
#if !hasFeature(Embedded)
        if let previous = context.response.bodyStream, previous !== response.bodyStream {
            await previous.cancel()
        }
#endif
        context.response.status = response.status
        context.response.body = response.body
#if !hasFeature(Embedded)
        if let stream = response.bodyStream { context.response.bodyStream = stream }
#endif
        context.response.headers.add(contentsOf: response.headers)
        if let trailers = response.trailers
        {
            if context.response.trailers == nil {
                context.response.trailers = [:]
            }
            context.response.trailers?.add(contentsOf: trailers)
        }
    }
}
#if !hasFeature(Embedded)
/// Adapts an ``HTTPRequestHandlerDataRouteClosure`` to ``HTTPRequestHandler``.
public struct HTTPRequestHandlerDataRouteClosureWrapper: HTTPRequestHandler {
    /// The wrapped data-producing route closure.
    public let closure: HTTPRequestHandlerDataRouteClosure

    /// Creates a wrapper around `closure`.
    public init(closure: @escaping HTTPRequestHandlerDataRouteClosure) {
        self.closure = closure
    }

    /// Invokes the wrapped closure and stores its bytes as the response body.
    public func route(context: inout HTTPContext) async throws {
        let data = try await closure(context.request)
        let response = data.http()
        if let previous = context.response.bodyStream, previous !== response.bodyStream {
            await previous.cancel()
        }
        context.response.status = response.status
        context.response.body = response.body
        if let stream = response.bodyStream { context.response.bodyStream = stream }
        context.response.headers.add(contentsOf: response.headers)
    }
}
#endif
/// Adapts an ``HTTPMiddlewareClosure`` to ``HTTPMiddleware``.
public struct HTTPMiddlewareClosureWrapper : HTTPMiddleware {
    /// The wrapped middleware closure.
    public let closure: HTTPMiddlewareClosure

    /// Creates a wrapper around `closure`.
    public init(closure: @escaping HTTPMiddlewareClosure) {
        self.closure = closure
    }

    /// Invokes the wrapped middleware closure.
    public func route(context: inout HTTPContext) async throws -> HTTPMiddlewareDecision {
        return try await closure(&context)
    }
}
