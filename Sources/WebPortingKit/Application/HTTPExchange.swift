import _Concurrency
#if !hasFeature(Embedded)
import Foundation

/// The application side of the transport boundary, shared by all future backends.
/// A backend supplies decoded metadata/bytes, applies the early body limit, then calls respond.
struct HTTPExchange<RoutingHandler: HTTPRoutingHandler>: Sendable {
    let app: HTTPApplication<RoutingHandler>
    let maximumBodySize: Int
    var transportGate: HTTPTransportGate? = nil

    func bodyLimit(for head: HTTPRequestHead) -> Int {
        let routeLimit = app.handler.maximumBodySize(for: head)
        return max(0, min(maximumBodySize, routeLimit ?? maximumBodySize))
    }

    /// nil means the routing policy requested that the transport close without a response.
    func respond(to head: HTTPRequestHead, body: HTTPBody?, trailers: HTTPHeaders?, stream: HTTPBodyStream? = nil) async -> HTTPResponse? {
        if var rejection = transportGate?.response(for: head) {
            prepareHTTPResponse(&rejection, method: head.method, version: head.version)
            return rejection
        }
        if let body, body.count > bodyLimit(for: head) {
            var response = HTTPResponse(status: .payloadTooLarge)
            prepareHTTPResponse(&response, method: head.method, version: head.version)
            return response
        }
        guard let url = httpRequestURL(head.uri) else { return HTTPResponse(status: .badRequest) }
        let request = HTTPRequest(url: url,
                                  method: head.method, headers: head.headers, body: body, trailers: trailers, bodyStream: stream, connectionProtocol: head.connectionProtocol)
        guard !request.path.isEmpty else { return HTTPResponse(status: .badRequest) }
        guard var response = await app.dispatch(request) else { return nil }
        if var rejection = transportGate?.response(for: head) {
            await response.bodyStream?.cancel()
            prepareHTTPResponse(&rejection, method: head.method, version: head.version)
            return rejection
        }
        let originalStream = response.bodyStream
        if response.connectionUpgrade != nil {
            await originalStream?.cancel()
            if head.version == .http1_1 || (head.version == .http2 && head.connectionProtocol != nil) { return response }
            response = HTTPResponse(status: .notImplemented)
        }
        prepareHTTPResponse(&response, method: head.method, version: head.version)
        if response.bodyStream == nil { await originalStream?.cancel() }
        return response
    }
}
#endif

// Keep middleware, route decisions and error handling independent of transport and buffering.
extension HTTPApplication {
    func dispatch(_ request: HTTPRequest) async -> HTTPResponse? {
        var context = HTTPContext(request: request)
        do {
            if try await handler.routeWithDecision(context: &context) == .respond {
                return context.response
            }
            #if !hasFeature(Embedded)
            await context.response.bodyStream?.cancel()
            #endif
            return nil
        } catch {
            #if !hasFeature(Embedded)
            await context.response.bodyStream?.cancel()
            if error is CancellationError { return nil }
            #endif
            if let bodyError = error as? HTTPBodyStreamError,
               bodyError == .limitExceeded || bodyError == .bufferFull {
                return HTTPResponse(status: .payloadTooLarge)
            }
            return errorFilter.response(for: error)
        }
    }
}
