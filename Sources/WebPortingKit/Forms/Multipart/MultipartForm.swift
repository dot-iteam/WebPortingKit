//
//  MultipartForm.swift
//  WebPortingKit
//
//  Created by Dot iTeam on 2026-05-30.
//

#if !hasFeature(Embedded)
import Foundation
#endif

/// A file-like part from a `multipart/form-data` request.
///
/// Decode parts into a `Decodable` model with ``MultipartFormDecoding``, where a property
/// typed as `Data`, ``MultipartFile``, `[Data]`, or `[MultipartFile]` receives the file(s).
public struct MultipartFile: CustomStringConvertible {
    /// The `name` parameter from `Content-Disposition`, if present.
    public var name: String?

    /// The part headers keyed by lowercased header name.
    public var headers: [String: String]

    /// Parsed parameters from the `Content-Disposition` header.
    public var contentDisposition: [String:String]

    /// The `filename` parameter from `Content-Disposition`, if present.
    public var filename: String?

    /// The part `Content-Type`, if present.
    public var contentType: String?

    /// The buffered part body.
    public var body: HTTPBody?

    #if !hasFeature(Embedded)
    /// The part body as Foundation data.
    public var data: Data? {
        get { body?.data }
        set { body = newValue.map(HTTPBody.init(data:)) }
    }
    #endif

    /// Parses a `Content-Disposition: form-data` header into lowercased parameters.
    ///
    /// - Parameter value: The raw `Content-Disposition` header value.
    public static func parseContentDisposition(value: String) -> [String:String] {
        guard let parsed = parseMIMEParameters(value), parsed.type == "form-data" else { return [:] }
        return parsed.parameters
    }

    #if !hasFeature(Embedded)
    /// Creates a multipart file part from parsed headers and optional body data.
    ///
    /// - Parameters:
    ///   - headers: Part headers keyed by lowercased header name.
    ///   - data: The raw part body bytes.
    public init(headers: [String : String], data: Data? = nil) {
        self.init(headers: headers, body: data.map(HTTPBody.init(data:)))
    }
    #else
    /// Creates a multipart file part without a body.
    public init(headers: [String: String]) { self.init(headers: headers, body: nil) }
    #endif

    /// Creates a multipart file part from headers and a buffered body.
    public init(headers: [String: String], body: HTTPBody?) {
        self.contentDisposition = Self.parseContentDisposition(value: headers["content-disposition"] ?? "")
        self.name = contentDisposition["name"]
        self.headers = headers
        self.filename = contentDisposition["filename"]
        self.contentType = headers["content-type"]
        self.body = body
    }

    /// Creates a multipart file part from headers and optional raw bytes.
    public init(headers: [String: String], bytes: [UInt8]?) {
        self.init(headers: headers, body: bytes.map { HTTPBody(bytes: $0) })
    }

    /// The raw part bytes. An empty part returns an empty array.
    public var bytes: [UInt8]? {
        get { body?.bytes }
        set { body = newValue.map { HTTPBody(bytes: $0) } }
    }

    /// A UTF-8 view of the part body for debugging.
    public var description: String {
        guard let body else { return "" }
        return body.getString(at: 0, length: body.count) ?? ""
    }
}
