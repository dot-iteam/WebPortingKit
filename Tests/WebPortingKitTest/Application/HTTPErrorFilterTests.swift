import Foundation
import Testing
@testable import WebPortingKit

struct HTTPErrorFilterTests {
    class BaseError: Error, @unchecked Sendable {}
    final class ChildError: BaseError, @unchecked Sendable {}
    struct PublicError: HTTPPublicError {
        let publicMessage = "Please try again."
    }
    struct SensitiveError: HTTPPublicError, HTTPSensitiveError {
        let publicMessage = "secret"
    }
    enum InternalError: LocalizedError {
        case secret
        var errorDescription: String? { "database password" }
    }

    private func message(_ response: HTTPResponse) -> String? {
        response.body.flatMap { $0.getString(at: $0.readerIndex, length: $0.readableBytes) }
    }

    @Test func defaultDisclosure() {
        let filter = HTTPErrorFilter()
        #expect(message(filter.response(for: PublicError())) == "Please try again.")
        #expect(message(filter.response(for: SensitiveError())) == filter.fallbackMessage)
        #if DEBUG
        #expect(message(filter.response(for: InternalError.secret)) == "database password")
        #else
        #expect(message(filter.response(for: InternalError.secret)) == filter.fallbackMessage)
        #endif
    }

    @Test func inheritedAllowAndDenyRules() {
        let filter = HTTPErrorFilter(
            fallbackMessage: "Hidden",
            allowsDetails: { $0 is BaseError },
            blocksDetails: { $0 is ChildError }
        )
        #expect(message(filter.response(for: BaseError())) != "Hidden")
        #expect(message(filter.response(for: ChildError())) == "Hidden")
        #expect(message(filter.response(for: PublicError())) == "Hidden")
    }

    @Test func denyOverridesAllow() {
        let filter = HTTPErrorFilter(allowsDetails: { _ in true }, blocksDetails: { $0 is InternalError })
        #expect(message(filter.response(for: InternalError.secret)) == filter.fallbackMessage)
        #expect(message(filter.response(for: SensitiveError())) == filter.fallbackMessage)
    }

    @Test func nonblankFallbackAndHeadFraming() {
        let filter = HTTPErrorFilter(fallbackMessage: "", allowsDetails: { _ in false })
        var response = filter.response(for: PublicError())
        #expect(message(response) == "An internal server error occurred.")
        #expect(response.headers.first(name: "cache-control") == "no-store")
        prepareHTTPResponse(&response, method: .HEAD, version: .http1_1)
        #expect(response.body == nil)
        #expect(response.headers.first(name: "content-length") == "34")
    }
}
