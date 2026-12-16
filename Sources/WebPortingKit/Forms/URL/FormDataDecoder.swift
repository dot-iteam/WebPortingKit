#if !hasFeature(Embedded)
import Foundation

/// Decodes a flat form-data dictionary (`[field: [values]]`) into a `Decodable`
/// value, driving the public ``FormDataDecoder``.
///
/// A field maps to a *list* of strings because form fields can repeat
/// (e.g. `tags=a&tags=b`). Scalar coercion happens lazily, against the target
/// type, so numeric-looking strings destined for `String` properties are left intact.
public struct FormDataDecoding {
    /// The decoded form fields, each mapping to its ordered list of raw string values.
    public var values: [String: [String]]
    /// Contextual information made available to `Decodable` types via `decoder.userInfo`.
    public var userInfo: [CodingUserInfoKey: Any]

    public init(values: [String: [String]], userInfo: [CodingUserInfoKey: Any] = [:]) {
        self.values = values
        self.userInfo = userInfo
    }

    public func decode<T: Decodable>(_ type: T.Type) throws -> T {
        try FormDataDecoder(values: values, userInfo: userInfo).decode(type)
    }
}

/// The backing storage for a ``FormDataDecoder``.
///
/// A decoder holds either a keyed object — each field name mapped to its ordered list of
/// raw string values — or a single field's list of values, which backs arrays and nested
/// single values.
public enum FormDataStorage {
    /// A keyed object: each field name mapped to its ordered list of raw string values.
    case dictionary([String: [String]])

    /// A single field's ordered list of raw string values.
    case values([String])

    /// The first value when this is a ``values(_:)`` case, otherwise `nil`.
    public var firstValue: String? {
        switch self {
        case .dictionary:
            return nil
        case .values(let values):
            return values.first
        }
    }
}

/// A `Decoder` over a flat form-data payload.
///
/// Construct one with ``init(values:userInfo:)`` and call ``decode(_:)``, or hand it
/// directly to a `Decodable`'s `init(from:)`. The `userInfo` supplied here is
/// propagated to every nested decoder created while decoding.
public final class FormDataDecoder: Decoder {
    private let storage: FormDataStorage
    public let codingPath: [any CodingKey]
    public let userInfo: [CodingUserInfoKey: Any]

    init(
        storage: FormDataStorage,
        codingPath: [any CodingKey],
        userInfo: [CodingUserInfoKey: Any]
    ) {
        self.storage = storage
        self.codingPath = codingPath
        self.userInfo = userInfo
    }

    public convenience init(values: [String: [String]], userInfo: [CodingUserInfoKey: Any] = [:]) {
        self.init(storage: .dictionary(values), codingPath: [], userInfo: userInfo)
    }

    public func decode<T: Decodable>(_ type: T.Type) throws -> T {
        try T(from: self)
    }

    public func container<Key: CodingKey>(keyedBy type: Key.Type) throws -> KeyedDecodingContainer<Key> {
        guard case .dictionary(let values) = storage else {
            throw DecodingError.typeMismatch(
                [String: [String]].self,
                DecodingError.Context(codingPath: codingPath, debugDescription: "Expected keyed form data")
            )
        }
        return KeyedDecodingContainer(
            FormDataKeyedDecodingContainer(values: values, codingPath: codingPath, userInfo: userInfo)
        )
    }

    public func unkeyedContainer() throws -> any UnkeyedDecodingContainer {
        guard case .values(let values) = storage else {
            throw DecodingError.typeMismatch(
                [String].self,
                DecodingError.Context(codingPath: codingPath, debugDescription: "Expected repeated form values")
            )
        }
        return FormDataUnkeyedDecodingContainer(values: values, codingPath: codingPath, userInfo: userInfo)
    }

    public func singleValueContainer() throws -> any SingleValueDecodingContainer {
        FormDataSingleValueDecodingContainer(value: storage.firstValue, codingPath: codingPath, userInfo: userInfo)
    }
}
#endif
