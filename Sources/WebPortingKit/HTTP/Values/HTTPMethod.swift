/// A case-sensitive method, including application-defined extension methods.
public struct HTTPMethod: RawRepresentable, Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public static let GET = Self(rawValue: "GET")
    public static let HEAD = Self(rawValue: "HEAD")
    public static let POST = Self(rawValue: "POST")
    public static let PUT = Self(rawValue: "PUT")
    public static let PATCH = Self(rawValue: "PATCH")
    public static let DELETE = Self(rawValue: "DELETE")
    public static let OPTIONS = Self(rawValue: "OPTIONS")
    public static let CONNECT = Self(rawValue: "CONNECT")
    public static let TRACE = Self(rawValue: "TRACE")
}
