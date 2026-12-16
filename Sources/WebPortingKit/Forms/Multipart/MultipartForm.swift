#if !hasFeature(Embedded)
//
//  MultipartForm.swift
//  WebPortingKit
//
//  Created by Dot iTeam on 2026-05-30.
//

import Foundation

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

    /// The raw bytes for the part body.
    public var data: Data?

    /// Parses a `Content-Disposition: form-data` header into lowercased parameters.
    ///
    /// - Parameter value: The raw `Content-Disposition` header value.
    public static func parseContentDisposition(value: String) -> [String:String] {
        guard let parsed = parseMIMEParameters(value), parsed.type == "form-data" else { return [:] }
        return parsed.parameters
    }

    /// Creates a multipart file part from parsed headers and optional body data.
    ///
    /// - Parameters:
    ///   - headers: Part headers keyed by lowercased header name.
    ///   - data: The raw part body bytes.
    public init(headers: [String : String], data: Data? = nil) {
        self.contentDisposition = Self.parseContentDisposition(value: headers["content-disposition"] ?? "")
        self.name = contentDisposition["name"]
        self.headers = headers
        self.filename = contentDisposition["filename"]
        self.contentType = headers["content-type"]
        self.data = data
    }

    /// A UTF-8 view of ``data`` for debugging, or an empty string when unavailable.
    public var description: String {
        guard let data else {
            return ""
        }
        return String(data: data, encoding: .utf8) ?? ""
    }
}
#endif
