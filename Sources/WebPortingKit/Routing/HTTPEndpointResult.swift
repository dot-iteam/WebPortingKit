import _Concurrency
/// An endpoint either completes an HTTP exchange or switches to a live protocol.
public enum HTTPEndpointResult: Sendable {
    case response(HTTPResponse)
    #if !hasFeature(Embedded)
    case connection(HTTPConnectionUpgrade)
    #endif
}

struct HTTPEndpointHandler: HTTPRequestHandler {
    let handle: @Sendable (HTTPRequest) async throws -> HTTPEndpointResult

    func route(context: inout HTTPContext) async throws {
        let result = try await handle(context.request)
        #if !hasFeature(Embedded)
        await context.response.bodyStream?.cancel()
        #endif
        switch result {
        case .response(let response): context.response = response
        #if !hasFeature(Embedded)
        case .connection(let upgrade):
            context.response = HTTPResponse()
            context.response.connectionUpgrade = upgrade
        #endif
        }
    }
}
