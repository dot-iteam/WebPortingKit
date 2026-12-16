#if !hasFeature(Embedded)
import Foundation

struct FormDataKeyedDecodingContainer<Key: CodingKey>: KeyedDecodingContainerProtocol {
    let values: [String: [String]]
    let codingPath: [any CodingKey]
    let userInfo: [CodingUserInfoKey: Any]

    var allKeys: [Key] {
        values.keys.compactMap(Key.init(stringValue:))
    }

    func contains(_ key: Key) -> Bool {
        values[key.stringValue] != nil
    }

    func decodeNil(forKey key: Key) throws -> Bool {
        values[key.stringValue] == nil
    }

    func decode(_ type: Bool.Type, forKey key: Key) throws -> Bool {
        try FormDataScalar.parse(type, from: rawValue(for: key), codingPath: codingPath + [key])
    }

    func decode(_ type: String.Type, forKey key: Key) throws -> String {
        try rawValue(for: key)
    }

    func decode(_ type: Double.Type, forKey key: Key) throws -> Double {
        try FormDataScalar.parse(type, from: rawValue(for: key), codingPath: codingPath + [key])
    }

    func decode(_ type: Float.Type, forKey key: Key) throws -> Float {
        try FormDataScalar.parse(type, from: rawValue(for: key), codingPath: codingPath + [key])
    }

    func decode(_ type: Int.Type, forKey key: Key) throws -> Int {
        try FormDataScalar.parse(type, from: rawValue(for: key), codingPath: codingPath + [key])
    }

    func decode(_ type: Int8.Type, forKey key: Key) throws -> Int8 {
        try FormDataScalar.parse(type, from: rawValue(for: key), codingPath: codingPath + [key])
    }

    func decode(_ type: Int16.Type, forKey key: Key) throws -> Int16 {
        try FormDataScalar.parse(type, from: rawValue(for: key), codingPath: codingPath + [key])
    }

    func decode(_ type: Int32.Type, forKey key: Key) throws -> Int32 {
        try FormDataScalar.parse(type, from: rawValue(for: key), codingPath: codingPath + [key])
    }

    func decode(_ type: Int64.Type, forKey key: Key) throws -> Int64 {
        try FormDataScalar.parse(type, from: rawValue(for: key), codingPath: codingPath + [key])
    }

    func decode(_ type: UInt.Type, forKey key: Key) throws -> UInt {
        try FormDataScalar.parse(type, from: rawValue(for: key), codingPath: codingPath + [key])
    }

    func decode(_ type: UInt8.Type, forKey key: Key) throws -> UInt8 {
        try FormDataScalar.parse(type, from: rawValue(for: key), codingPath: codingPath + [key])
    }

    func decode(_ type: UInt16.Type, forKey key: Key) throws -> UInt16 {
        try FormDataScalar.parse(type, from: rawValue(for: key), codingPath: codingPath + [key])
    }

    func decode(_ type: UInt32.Type, forKey key: Key) throws -> UInt32 {
        try FormDataScalar.parse(type, from: rawValue(for: key), codingPath: codingPath + [key])
    }

    func decode(_ type: UInt64.Type, forKey key: Key) throws -> UInt64 {
        try FormDataScalar.parse(type, from: rawValue(for: key), codingPath: codingPath + [key])
    }

    func decode<T: Decodable>(_ type: T.Type, forKey key: Key) throws -> T {
        guard let keyValues = values[key.stringValue] else {
            throw DecodingError.keyNotFound(
                key,
                DecodingError.Context(codingPath: codingPath, debugDescription: "Missing form field")
            )
        }
        if type == Date.self {
            return try FormDataScalar.parseDate(from: rawValue(for: key), codingPath: codingPath + [key]) as! T
        }
        return try T(from: FormDataDecoder(storage: .values(keyValues), codingPath: codingPath + [key], userInfo: userInfo))
    }

    func nestedContainer<NestedKey: CodingKey>(keyedBy type: NestedKey.Type, forKey key: Key) throws -> KeyedDecodingContainer<NestedKey> {
        throw DecodingError.typeMismatch(
            [String: [String]].self,
            DecodingError.Context(codingPath: codingPath + [key], debugDescription: "Nested keyed form data is not supported")
        )
    }

    func nestedUnkeyedContainer(forKey key: Key) throws -> any UnkeyedDecodingContainer {
        guard let keyValues = values[key.stringValue] else {
            throw DecodingError.keyNotFound(
                key,
                DecodingError.Context(codingPath: codingPath, debugDescription: "Missing form field")
            )
        }
        return FormDataUnkeyedDecodingContainer(values: keyValues, codingPath: codingPath + [key], userInfo: userInfo)
    }

    func superDecoder() throws -> any Decoder {
        FormDataDecoder(storage: .dictionary(values), codingPath: codingPath, userInfo: userInfo)
    }

    func superDecoder(forKey key: Key) throws -> any Decoder {
        guard let keyValues = values[key.stringValue] else {
            throw DecodingError.keyNotFound(
                key,
                DecodingError.Context(codingPath: codingPath, debugDescription: "Missing form field")
            )
        }
        return FormDataDecoder(storage: .values(keyValues), codingPath: codingPath + [key], userInfo: userInfo)
    }

    private func rawValue(for key: Key) throws -> String {
        guard let value = values[key.stringValue]?.first else {
            throw DecodingError.keyNotFound(
                key,
                DecodingError.Context(codingPath: codingPath, debugDescription: "Missing form field")
            )
        }
        return value
    }
}
#endif
