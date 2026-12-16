/// An HTTP status code and optional custom HTTP/1 reason phrase.
/// Equality and hashing use the numeric code; the reason phrase is presentation metadata.
public struct HTTPResponseStatus: Sendable, Hashable {
    public let code: UInt
    private let customReasonPhrase: String?
    public init(statusCode: Int, reasonPhrase: String? = nil) {
        // Invalid input is retained as an invalid code for response validation, never trapped.
        self.code = UInt(exactly: statusCode) ?? 0
        self.customReasonPhrase = reasonPhrase
    }
    public var reasonPhrase: String {
        if let customReasonPhrase { return customReasonPhrase }
        switch code {
        case 100: return "Continue"
        case 101: return "Switching Protocols"
        case 102: return "Processing"
        case 103: return "Early Hints"
        case 200: return "OK"
        case 201: return "Created"
        case 202: return "Accepted"
        case 203: return "Non-Authoritative Information"
        case 204: return "No Content"
        case 205: return "Reset Content"
        case 206: return "Partial Content"
        case 207: return "Multi-Status"
        case 208: return "Already Reported"
        case 226: return "IM Used"
        case 300: return "Multiple Choices"
        case 301: return "Moved Permanently"
        case 302: return "Found"
        case 303: return "See Other"
        case 304: return "Not Modified"
        case 305: return "Use Proxy"
        case 307: return "Temporary Redirect"
        case 308: return "Permanent Redirect"
        case 400: return "Bad Request"
        case 401: return "Unauthorized"
        case 402: return "Payment Required"
        case 403: return "Forbidden"
        case 404: return "Not Found"
        case 405: return "Method Not Allowed"
        case 406: return "Not Acceptable"
        case 407: return "Proxy Authentication Required"
        case 408: return "Request Timeout"
        case 409: return "Conflict"
        case 410: return "Gone"
        case 411: return "Length Required"
        case 412: return "Precondition Failed"
        case 413: return "Payload Too Large"
        case 414: return "URI Too Long"
        case 415: return "Unsupported Media Type"
        case 416: return "Range Not Satisfiable"
        case 417: return "Expectation Failed"
        case 418: return "I'm a teapot"
        case 421: return "Misdirected Request"
        case 422: return "Unprocessable Entity"
        case 423: return "Locked"
        case 424: return "Failed Dependency"
        case 425: return "Too Early"
        case 426: return "Upgrade Required"
        case 428: return "Precondition Required"
        case 429: return "Too Many Requests"
        case 431: return "Request Header Fields Too Large"
        case 451: return "Unavailable For Legal Reasons"
        case 500: return "Internal Server Error"
        case 501: return "Not Implemented"
        case 502: return "Bad Gateway"
        case 503: return "Service Unavailable"
        case 504: return "Gateway Timeout"
        case 505: return "HTTP Version Not Supported"
        case 506: return "Variant Also Negotiates"
        case 507: return "Insufficient Storage"
        case 508: return "Loop Detected"
        case 510: return "Not Extended"
        case 511: return "Network Authentication Required"
        default: return ""
        }
    }
    public static func == (lhs: Self, rhs: Self) -> Bool { lhs.code == rhs.code }
    public func hash(into hasher: inout Hasher) { hasher.combine(code) }
    public static let `continue` = Self(statusCode: 100)
    public static let `switchingProtocols` = Self(statusCode: 101)
    public static let `processing` = Self(statusCode: 102)
    public static let `earlyHints` = Self(statusCode: 103)
    public static let `ok` = Self(statusCode: 200)
    public static let `created` = Self(statusCode: 201)
    public static let `accepted` = Self(statusCode: 202)
    public static let `nonAuthoritativeInformation` = Self(statusCode: 203)
    public static let `noContent` = Self(statusCode: 204)
    public static let `resetContent` = Self(statusCode: 205)
    public static let `partialContent` = Self(statusCode: 206)
    public static let `multiStatus` = Self(statusCode: 207)
    public static let `alreadyReported` = Self(statusCode: 208)
    public static let `imUsed` = Self(statusCode: 226)
    public static let `multipleChoices` = Self(statusCode: 300)
    public static let `movedPermanently` = Self(statusCode: 301)
    public static let `found` = Self(statusCode: 302)
    public static let `seeOther` = Self(statusCode: 303)
    public static let `notModified` = Self(statusCode: 304)
    public static let `useProxy` = Self(statusCode: 305)
    public static let `temporaryRedirect` = Self(statusCode: 307)
    public static let `permanentRedirect` = Self(statusCode: 308)
    public static let `badRequest` = Self(statusCode: 400)
    public static let `unauthorized` = Self(statusCode: 401)
    public static let `paymentRequired` = Self(statusCode: 402)
    public static let `forbidden` = Self(statusCode: 403)
    public static let `notFound` = Self(statusCode: 404)
    public static let `methodNotAllowed` = Self(statusCode: 405)
    public static let `notAcceptable` = Self(statusCode: 406)
    public static let `proxyAuthenticationRequired` = Self(statusCode: 407)
    public static let `requestTimeout` = Self(statusCode: 408)
    public static let `conflict` = Self(statusCode: 409)
    public static let `gone` = Self(statusCode: 410)
    public static let `lengthRequired` = Self(statusCode: 411)
    public static let `preconditionFailed` = Self(statusCode: 412)
    public static let `payloadTooLarge` = Self(statusCode: 413)
    public static let `uriTooLong` = Self(statusCode: 414)
    public static let `unsupportedMediaType` = Self(statusCode: 415)
    public static let `rangeNotSatisfiable` = Self(statusCode: 416)
    public static let `expectationFailed` = Self(statusCode: 417)
    public static let `imATeapot` = Self(statusCode: 418)
    public static let `misdirectedRequest` = Self(statusCode: 421)
    public static let `unprocessableEntity` = Self(statusCode: 422)
    public static let `locked` = Self(statusCode: 423)
    public static let `failedDependency` = Self(statusCode: 424)
    public static let `tooEarly` = Self(statusCode: 425)
    public static let `upgradeRequired` = Self(statusCode: 426)
    public static let `preconditionRequired` = Self(statusCode: 428)
    public static let `tooManyRequests` = Self(statusCode: 429)
    public static let `requestHeaderFieldsTooLarge` = Self(statusCode: 431)
    public static let `unavailableForLegalReasons` = Self(statusCode: 451)
    public static let `internalServerError` = Self(statusCode: 500)
    public static let `notImplemented` = Self(statusCode: 501)
    public static let `badGateway` = Self(statusCode: 502)
    public static let `serviceUnavailable` = Self(statusCode: 503)
    public static let `gatewayTimeout` = Self(statusCode: 504)
    public static let `httpVersionNotSupported` = Self(statusCode: 505)
    public static let `variantAlsoNegotiates` = Self(statusCode: 506)
    public static let `insufficientStorage` = Self(statusCode: 507)
    public static let `loopDetected` = Self(statusCode: 508)
    public static let `notExtended` = Self(statusCode: 510)
    public static let `networkAuthenticationRequired` = Self(statusCode: 511)
}
