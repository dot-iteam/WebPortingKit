/// HTTP protocol version, independent of the codec implementation.
public struct HTTPVersion: Hashable, Sendable {
    public let major: Int
    public let minor: Int
    public init(major: Int, minor: Int) { self.major = major; self.minor = minor }
    public static let http1_0 = Self(major: 1, minor: 0)
    public static let http1_1 = Self(major: 1, minor: 1)
    public static let http2 = Self(major: 2, minor: 0)
}
