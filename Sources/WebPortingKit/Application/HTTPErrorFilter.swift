import _Concurrency
#if !hasFeature(Embedded)
import Foundation
#endif

/// Adopt on errors whose message is intended for clients, including in release builds.
/// Classes can adopt this protocol on a base error class.
public protocol HTTPPublicError: Error {
    var publicMessage: String { get }
}

/// Marks errors whose details must never be returned by HTTPErrorFilter.
/// This takes precedence over HTTPPublicError and all allow rules.
public protocol HTTPSensitiveError: Error {}

/// Controls disclosure of thrown route and middleware errors.
/// Block rules always win. Rules inspect the thrown error itself, not nested errors.
/// Closures run on the channel event loop and must not block.
public struct HTTPErrorFilter: Sendable {
    public var fallbackMessage: String
    private let allowsDetails: @Sendable (any Error) -> Bool
    private let blocksDetails: @Sendable (any Error) -> Bool

    /// Debug builds show details by default; release builds only show HTTPPublicError.
    /// Supplying allowsDetails replaces that default (including for public errors).
    /// Use `error is MyBaseError` to match a class and its subclasses, or pattern
    /// matching to allow/block individual enum cases.
    public init(
        fallbackMessage: String = "An internal server error occurred.",
        allowsDetails: (@Sendable (any Error) -> Bool)? = nil,
        blocksDetails: @escaping @Sendable (any Error) -> Bool = { _ in false }
    ) {
        self.fallbackMessage = fallbackMessage
        self.allowsDetails = allowsDetails ?? { error in
            #if hasFeature(Embedded)
            return false
            #elseif DEBUG
            return true
            #else
            return error is any HTTPPublicError
            #endif
        }
        self.blocksDetails = blocksDetails
    }

    /// Returns a plain-text 500 response. Blocked errors never have their description read.
    public func response(for error: any Error) -> HTTPResponse {
        #if hasFeature(Embedded)
        // Dynamic protocol casts and localized error descriptions require the full runtime.
        let message = fallbackMessage
        #else
        let message: String
        if error is any HTTPSensitiveError || blocksDetails(error) || !allowsDetails(error) {
            message = fallbackMessage
        } else if let publicError = error as? any HTTPPublicError {
            message = publicError.publicMessage
        } else {
            message = error.localizedDescription
        }
        #endif
        return HTTPResponse(
            status: .internalServerError,
            headers: HTTPHeaders([
                ("content-type", "text/plain; charset=utf-8"),
                ("cache-control", "no-store"),
                ("x-content-type-options", "nosniff")
            ]),
            body: HTTPBody(string: message.isEmpty ? "An internal server error occurred." : message)
        )
    }
}
