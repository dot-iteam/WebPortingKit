//
//  LastModified.swift
//  WebPortingKit
//
//  Created by Dot iTeam on 2026-06-13.
//

#if !hasFeature(Embedded)
import Foundation
#endif

/// A `Last-Modified` header value rounded to HTTP-date precision.
///
/// HTTP dates do not carry fractional seconds. The stored date is rounded down to
/// whole seconds so comparison and serialization match the value sent on the wire.
public struct HTTPLastModified: Sendable, Hashable {
    /// Whole Unix seconds, when representable.
    #if hasFeature(Embedded)
    private let seconds: Int64
    public var unixSeconds: Int64? { seconds }
    #else
    public var unixSeconds: Int64? { Int64(exactly: date.timeIntervalSince1970) }

    /// The modification date rounded down to whole seconds.
    public let date: Date

    /// Creates a last-modified value by rounding down to a whole second.
    public init(_ date: Date) {
        self.date = date.roundedDownToHTTPDate
    }
    #endif

    /// Creates a validator from an HTTP-date timestamp supported on every platform.
    public init?(unixSeconds: Int64) {
        guard HTTPDate.string(unixSeconds: unixSeconds) != nil else { return nil }
        #if hasFeature(Embedded)
        self.seconds = unixSeconds
        #else
        self.date = Date(timeIntervalSince1970: Double(unixSeconds))
        #endif
    }

    /// The RFC 1123 HTTP-date string used in a `Last-Modified` header.
    public var headerValue: String {
        #if hasFeature(Embedded)
        unixSeconds.flatMap(HTTPDate.string(unixSeconds:)) ?? ""
        #else
        httpDateString(from: date)
        #endif
    }

    #if !hasFeature(Embedded)
    /// Creates a last-modified validator, rounding `date` down to whole seconds.
    ///
    /// A factory alternative to ``init(_:)``.
    ///
    /// - Parameter date: The resource modification date.
    /// - Returns: The last-modified validator.
    public static func from(date: Date) -> HTTPLastModified {
        .init(date)
    }
    #endif
}

extension HTTPHeaders {
    /// Adds a `Last-Modified` header.
    ///
    /// - Parameter lastModified: The value to serialize into the header.
    public mutating func add(lastModified: HTTPLastModified) {
        self.add(name: "last-modified", value: lastModified.headerValue)
    }

    /// A valid IMF-fixdate request validator as whole Unix seconds.
    public var ifModifiedSinceUnixSeconds: Int64? {
        first(name: "if-modified-since").flatMap(HTTPDate.unixSeconds(from:))
    }

    #if !hasFeature(Embedded)
    /// The parsed `If-Modified-Since` request header, if present and valid.
    public var ifModifiedSince: Date? {
        guard let value = self.first(name: "if-modified-since") else {
            return nil
        }
        return httpDate(from: value)
    }
    #endif
}

#if !hasFeature(Embedded)
/// Returns whether `request` can be answered with `304 Not Modified` for `lastModified`.
///
/// - Parameters:
///   - request: The incoming request containing optional conditional headers.
///   - lastModified: The current resource modification date.
public func isNotModified(request: HTTPRequest, lastModified: Date) -> Bool {
    guard request.method == .GET || request.method == .HEAD,
          request.headers.ifNoneMatch == nil,
          let requestedDate = request.headers.ifModifiedSince else {
        return false
    }

    return lastModified.roundedDownToHTTPDate <= requestedDate
}

/// Formats `date` as an RFC 1123 HTTP-date string in GMT.
///
/// Fractional seconds are rounded down before formatting.
public func httpDateString(from date: Date) -> String {
    HTTPDateFormatter.string(from: date.roundedDownToHTTPDate)
}

/// Parses an RFC 1123 HTTP-date string.
///
/// - Parameter value: A date string such as `Tue, 14 Nov 2023 22:13:20 GMT`.
public func httpDate(from value: String) -> Date? {
    HTTPDateFormatter.date(from: value)
}

private enum HTTPDateFormatter {
    private static let lock = NSLock()
    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        return formatter
    }()

    static func string(from date: Date) -> String {
        lock.lock()
        defer { lock.unlock() }
        return formatter.string(from: date)
    }

    static func date(from value: String) -> Date? {
        lock.lock()
        defer { lock.unlock() }
        return formatter.date(from: value)
    }
}

private extension Date {
    var roundedDownToHTTPDate: Date {
        Date(timeIntervalSince1970: floor(self.timeIntervalSince1970))
    }
}
#endif
