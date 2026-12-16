import Testing
@testable import WebPortingKit

actor BodyRecorder {
    private var receivedBody: String?
    private var routeCallCount = 0

    func record(_ body: String?) {
        receivedBody = body
        routeCallCount += 1
    }

    func body() -> String? {
        receivedBody
    }

    func calls() -> Int {
        routeCallCount
    }
}

enum RouteError: Error {
    case failed
}

func stringBody(from request: HTTPRequest) async throws -> String? {
    let body = try await request.collectBody(upTo: 16 * 1024 * 1024)
    return body.getString(at: 0, length: body.count)
}

