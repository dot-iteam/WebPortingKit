#if !hasFeature(Embedded)
import Foundation

/// Decodes the parts of a `multipart/form-data` request into a `Decodable` value,
/// driving the public ``MultipartFormDecoder``.
///
/// Unlike ``FormDataDecoding`` (which only sees text fields), this driver keeps the
/// raw parts, so a target type can mix text fields with file parts. A property may be:
///
/// - a scalar (`String`, `Int`, `Bool`, `Double`, `Date`, …) — coerced from the part's
///   UTF-8 text, lazily against the target type;
/// - `Data` — the part's raw bytes;
/// - ``MultipartFile`` — the whole part (headers, filename, content type, bytes);
/// - `[Data]` / `[MultipartFile]` — every part sharing that field name.
public struct MultipartFormDecoding {
    /// The parts to decode, in the order they appeared in the request.
    public var parts: [MultipartFile]
    /// Contextual information made available to `Decodable` types via `decoder.userInfo`.
    public var userInfo: [CodingUserInfoKey: Any]
    private var malformedStream = false

    public init(parts: [MultipartFile], userInfo: [CodingUserInfoKey: Any] = [:]) {
        self.parts = parts
        self.userInfo = userInfo
    }

    /// Drains a copy of `stream` into a list of parts and decodes from it.
    public init(stream: MultipartFormStream, userInfo: [CodingUserInfoKey: Any] = [:]) {
        var stream = stream
        var collected: [MultipartFile] = []
        while let part = stream.next() {
            collected.append(part)
        }
        self.init(parts: collected, userInfo: userInfo)
        self.malformedStream = stream.isMalformed
    }

    public func decode<T: Decodable>(_ type: T.Type) throws -> T {
        guard !malformedStream else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Malformed multipart body"))
        }
        return try MultipartFormDecoder(parts: parts, userInfo: userInfo).decode(type)
    }
}

/// The backing storage for a ``MultipartFormDecoder``.
///
/// A decoder holds either a keyed object — each field name mapped to the parts that share
/// it — or a single field's list of parts, which backs arrays and nested single values.
public enum MultipartFormStorage {
    /// A keyed object: each field name mapped to the parts that share it.
    case dictionary([String: [MultipartFile]])

    /// A single field's parts, used for arrays and nested single values.
    case parts([MultipartFile])

    /// The first part when this is a ``parts(_:)`` case, otherwise `nil`.
    public var firstPart: MultipartFile? {
        switch self {
        case .dictionary:
            return nil
        case .parts(let parts):
            return parts.first
        }
    }
}

/// A `Decoder` over the parts of a `multipart/form-data` request.
///
/// Construct one with ``init(parts:userInfo:)`` and call ``decode(_:)``, or hand it to a
/// `Decodable`'s `init(from:)`. Beyond the scalar coercion that ``FormDataDecoder``
/// performs, this decoder also yields `Data`, ``MultipartFile``, `[Data]`, and
/// `[MultipartFile]` directly from the request's file parts.
public final class MultipartFormDecoder: Decoder {
    private let storage: MultipartFormStorage
    public let codingPath: [any CodingKey]
    public let userInfo: [CodingUserInfoKey: Any]

    init(
        storage: MultipartFormStorage,
        codingPath: [any CodingKey],
        userInfo: [CodingUserInfoKey: Any]
    ) {
        self.storage = storage
        self.codingPath = codingPath
        self.userInfo = userInfo
    }

    /// Creates a decoder from an ordered list of parts, grouping them by field name.
    public convenience init(parts: [MultipartFile], userInfo: [CodingUserInfoKey: Any] = [:]) {
        var grouped: [String: [MultipartFile]] = [:]
        for part in parts {
            guard let name = part.name else { continue }
            grouped[name, default: []].append(part)
        }
        self.init(storage: .dictionary(grouped), codingPath: [], userInfo: userInfo)
    }

    public func decode<T: Decodable>(_ type: T.Type) throws -> T {
        try T(from: self)
    }

    public func container<Key: CodingKey>(keyedBy type: Key.Type) throws -> KeyedDecodingContainer<Key> {
        guard case .dictionary(let values) = storage else {
            throw DecodingError.typeMismatch(
                [String: [MultipartFile]].self,
                DecodingError.Context(codingPath: codingPath, debugDescription: "Expected keyed multipart data")
            )
        }
        return KeyedDecodingContainer(
            MultipartFormKeyedDecodingContainer(values: values, codingPath: codingPath, userInfo: userInfo)
        )
    }

    public func unkeyedContainer() throws -> any UnkeyedDecodingContainer {
        guard case .parts(let parts) = storage else {
            throw DecodingError.typeMismatch(
                [MultipartFile].self,
                DecodingError.Context(codingPath: codingPath, debugDescription: "Expected repeated multipart parts")
            )
        }
        return MultipartFormUnkeyedDecodingContainer(parts: parts, codingPath: codingPath, userInfo: userInfo)
    }

    public func singleValueContainer() throws -> any SingleValueDecodingContainer {
        MultipartFormSingleValueDecodingContainer(part: storage.firstPart, codingPath: codingPath, userInfo: userInfo)
    }
}

/// The UTF-8 text of a part's body, or `nil` when it is absent or not valid UTF-8.
func multipartText(_ part: MultipartFile) -> String? {
    part.data.flatMap { String(data: $0, encoding: .utf8) }
}
#endif
