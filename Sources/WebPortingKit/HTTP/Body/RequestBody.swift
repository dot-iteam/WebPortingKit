#if !hasFeature(Embedded)
//
//  RequestBody.swift
//  WebPortingKit
//
//  Created by Dot iTeam on 2026-05-29.
//

import Foundation


extension HTTPRequest {
    /// Decodes the request body into `Form`, choosing the decoder from the `Content-Type`.
    ///
    /// - `application/json` → `JSONDecoder`
    /// - `application/x-www-form-urlencoded` → ``FormDataDecoding``
    /// - `multipart/form-data` → ``MultipartFormDecoding`` (so `Form` may include `Data`,
    ///   ``MultipartFile``, `[Data]`, or `[MultipartFile]` properties for file parts)
    ///
    /// For any other content type, `fallback` is invoked with the raw body bytes and the
    /// lowercased media type — or `nil` when the request had no `Content-Type` — letting the
    /// caller decode custom formats.
    ///
    /// - Parameters:
    ///   - type: The expected Swift model type (inferred from context when omitted).
    ///   - fallback: A decoder invoked with `(body, mediaType)` when the built-in decoders do
    ///     not recognize the content type. `mediaType` is `nil` when the request had none.
    /// - Returns: The decoded value, or `nil` when the body is missing, decoding fails, or no
    ///   `fallback` handled an unrecognized content type.
    func getForm<Form: Decodable>(
        _ type: Form.Type = Form.self,
        fallback: ((_ body: Data, _ mediaType: String?) throws -> Form?)? = nil
    ) -> Form? {
        guard let body else {
            return nil
        }
        let data = body.data
        guard let contentType = headers.first(name: "content-type") else {
            guard let fallback else { return nil }
            return try? fallback(data, nil)
        }
        switch requestMediaType(contentType) {
        case "application/json":
            return try? JSONDecoder().decode(Form.self, from: data)
        case "application/x-www-form-urlencoded":
            guard let string = String(data: data, encoding: .utf8) else { return nil }
            return decodeFormURL(Form.self, string)
        case "multipart/form-data":
            guard let stream = MultipartFormStream(data: data, contentType: contentType) else {
                return nil
            }
            return try? MultipartFormDecoding(stream: stream).decode(Form.self)
        case let media:
            guard let fallback else { return nil }
            return try? fallback(data, media)
        }
    }

    /// Decodes the request body into `Form`, choosing the decoder from the `Content-Type`,
    /// and falling back to an *asynchronous* decoder for unrecognized content types.
    ///
    /// Use this overload when mapping the body to `Form` requires asynchronous work — for
    /// example, reading from a database, a configuration store, or another async source. The
    /// built-in JSON, form-url-encoded, and multipart decoders still run synchronously; only
    /// unrecognized content types reach `fallback`.
    ///
    /// - Parameters:
    ///   - type: The expected Swift model type (inferred from context when omitted).
    ///   - fallback: An async decoder invoked with `(body, mediaType)` when the built-in
    ///     decoders do not recognize the content type. `mediaType` is `nil` when the request
    ///     had none.
    /// - Returns: The decoded value, or `nil` when the body is missing, decoding fails, or the
    ///   fallback returns `nil` or throws.
    func getForm<Form: Decodable>(
        _ type: Form.Type = Form.self,
        fallback: (_ body: Data, _ mediaType: String?) async throws -> Form?
    ) async -> Form? {
        guard let body else {
            return nil
        }
        let data = body.data
        guard let contentType = headers.first(name: "content-type") else {
            return try? await fallback(data, nil)
        }
        switch requestMediaType(contentType) {
        case "application/json":
            return try? JSONDecoder().decode(Form.self, from: data)
        case "application/x-www-form-urlencoded":
            guard let string = String(data: data, encoding: .utf8) else { return nil }
            return decodeFormURL(Form.self, string)
        case "multipart/form-data":
            guard let stream = MultipartFormStream(data: data, contentType: contentType) else {
                return nil
            }
            return try? MultipartFormDecoding(stream: stream).decode(Form.self)
        case let media:
            return try? await fallback(data, media)
        }
    }
}

extension HTTPRequest {
    /// Read after consuming a streaming body through EOF.
    public func receivedTrailers() async throws -> HTTPHeaders {
        if let bodyStream { return try await bodyStream.trailers() }
        return trailers ?? .init()
    }

    /// Collects a body once with an explicit allocation budget. Streaming failures are not swallowed.
    public func collectBody(upTo limit: Int) async throws -> HTTPBody {
        guard limit >= 0 else { throw HTTPBodyStreamError.invalidLimit }
        if let bodyStream { return try await bodyStream.collect(upTo: limit) }
        let value = body ?? HTTPBody()
        guard value.count <= limit else { throw HTTPBodyStreamError.limitExceeded }
        try Task.checkCancellation()
        return value
    }

    /// Bounded decoding for network requests. nil means decoding failed; I/O and limit errors throw.
    public func getForm<Form: Decodable>(
        _ type: Form.Type = Form.self, upTo limit: Int,
        fallback: ((_ body: Data, _ mediaType: String?) throws -> Form?)? = nil
    ) async throws -> Form? {
        let bytes = try await collectBody(upTo: limit)
        let buffered = HTTPRequest(url: url, method: method, headers: headers, body: bytes)
        return buffered.getForm(type, fallback: fallback)
    }

    /// Bounded decoding with an asynchronous fallback. Collection errors propagate.
    public func getForm<Form: Decodable>(
        _ type: Form.Type = Form.self, upTo limit: Int,
        fallback: (_ body: Data, _ mediaType: String?) async throws -> Form?
    ) async throws -> Form? {
        let bytes = try await collectBody(upTo: limit)
        let buffered = HTTPRequest(url: url, method: method, headers: headers, body: bytes)
        return await buffered.getForm(type, fallback: fallback)
    }
    /// Bounded model decoding with a byte-array fallback for custom media types.
    @_disfavoredOverload
    public func getForm<Form: Decodable>(
        _ type: Form.Type = Form.self, upTo limit: Int,
        bytesFallback: @escaping (_ bytes: [UInt8], _ mediaType: String?) throws -> Form?
    ) async throws -> Form? {
        try await getForm(type, upTo: limit, fallback: { data, mediaType in
            try bytesFallback(Array(data), mediaType)
        })
    }

    /// Bounded model decoding with an asynchronous byte-array fallback.
    @_disfavoredOverload
    public func getForm<Form: Decodable>(
        _ type: Form.Type = Form.self, upTo limit: Int,
        bytesFallback: (_ bytes: [UInt8], _ mediaType: String?) async throws -> Form?
    ) async throws -> Form? {
        try await getForm(type, upTo: limit, fallback: { data, mediaType in
            try await bytesFallback(Array(data), mediaType)
        })
    }
}

extension HTTPResponse {
    /// Explicit bounded collection for tests or applications that need buffered response bytes.
    public func collectBody(upTo limit: Int) async throws -> HTTPBody {
        guard limit >= 0 else { throw HTTPBodyStreamError.invalidLimit }
        if let bodyStream { return try await bodyStream.collect(upTo: limit) }
        let value = body ?? HTTPBody()
        guard value.count <= limit else { throw HTTPBodyStreamError.limitExceeded }
        try Task.checkCancellation()
        return value
    }
}
#endif


private func requestMediaType(_ contentType: String) -> String? {
    guard let first = contentType.split(separator: ";", maxSplits: 1, omittingEmptySubsequences: false).first else {
        return nil
    }
    let type = trimHTTPWhitespace(first).lowercased()
    return type.isEmpty ? nil : type
}

extension HTTPResponse {
    /// Reads buffered or streamed response bytes with a byte limit.
    public func collectBytes(upTo limit: Int) async throws -> [UInt8] {
        try await collectBody(upTo: limit).bytes
    }
}

extension HTTPRequest {
    /// The buffered request bytes. Use `collectBytes(upTo:)` for network bodies.
    public var bytes: [UInt8]? { body?.bytes }

    /// Reads buffered or streamed request bytes with a byte limit.
    public func collectBytes(upTo limit: Int) async throws -> [UInt8] {
        try await collectBody(upTo: limit).bytes
    }

    /// Reads the request once and invokes an application decoder with bytes and media type.
    public func decodeBytes<Value>(
        upTo limit: Int, using decode: ([UInt8], String?) async throws -> Value
    ) async throws -> Value {
        let bytes = try await collectBytes(upTo: limit)
        return try await decode(bytes, mediaType)
    }

    /// The lowercased media type without its parameters, when supplied.
    public var mediaType: String? {
        headers.first(name: "content-type").flatMap(requestMediaType)
    }

    /// Collects the body once, then calls an application decoder with the body and media type.
    /// Collection errors and errors from the decoder propagate to the caller.
    public func decodeBody<Value>(
        upTo limit: Int, using decode: (HTTPBody, String?) async throws -> Value
    ) async throws -> Value {
        let body = try await collectBody(upTo: limit)
        return try await decode(body, mediaType)
    }

    /// Reads a bounded URL-encoded form into its raw fields.
    /// Returns nil when the media type, UTF-8, or percent encoding is invalid.
    public func formFields(upTo limit: Int) async throws -> [String: [String]]? {
        guard mediaType == "application/x-www-form-urlencoded" else { return nil }
        let value = try await collectBody(upTo: limit)
        guard let text = value.getString(at: 0, length: value.count) else { return nil }
        return parseValidFormURLValues(text)
    }

    /// Collects a bounded multipart body and validates every part before returning it.
    /// Returns nil for an unsupported media type or malformed multipart body.
    public func multipartParts(upTo limit: Int, maximumParts: Int = 256) async throws -> [MultipartFile]? {
        guard maximumParts >= 0 else { throw HTTPBodyStreamError.invalidLimit }
        guard mediaType == "multipart/form-data", let contentType = headers.first(name: "content-type") else {
            return nil
        }
        let body = try await collectBody(upTo: limit)
        guard var parser = MultipartFormStream(body: body, contentType: contentType) else { return nil }
        var parts: [MultipartFile] = []
        while let part = parser.next() {
            guard parts.count < maximumParts else { throw HTTPBodyStreamError.limitExceeded }
            parts.append(part)
        }
        return parser.isMalformed ? nil : parts
    }
}
