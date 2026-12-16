#if !hasFeature(Embedded)
import Foundation

struct MultipartFormKeyedDecodingContainer<Key: CodingKey>: KeyedDecodingContainerProtocol {
    let values: [String: [MultipartFile]]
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
        try FormDataScalar.parse(type, from: text(for: key), codingPath: path(for: key))
    }

    func decode(_ type: String.Type, forKey key: Key) throws -> String {
        try text(for: key)
    }

    func decode(_ type: Double.Type, forKey key: Key) throws -> Double {
        try FormDataScalar.parse(type, from: text(for: key), codingPath: path(for: key))
    }

    func decode(_ type: Float.Type, forKey key: Key) throws -> Float {
        try FormDataScalar.parse(type, from: text(for: key), codingPath: path(for: key))
    }

    func decode(_ type: Int.Type, forKey key: Key) throws -> Int {
        try FormDataScalar.parse(type, from: text(for: key), codingPath: path(for: key))
    }

    func decode(_ type: Int8.Type, forKey key: Key) throws -> Int8 {
        try FormDataScalar.parse(type, from: text(for: key), codingPath: path(for: key))
    }

    func decode(_ type: Int16.Type, forKey key: Key) throws -> Int16 {
        try FormDataScalar.parse(type, from: text(for: key), codingPath: path(for: key))
    }

    func decode(_ type: Int32.Type, forKey key: Key) throws -> Int32 {
        try FormDataScalar.parse(type, from: text(for: key), codingPath: path(for: key))
    }

    func decode(_ type: Int64.Type, forKey key: Key) throws -> Int64 {
        try FormDataScalar.parse(type, from: text(for: key), codingPath: path(for: key))
    }

    func decode(_ type: UInt.Type, forKey key: Key) throws -> UInt {
        try FormDataScalar.parse(type, from: text(for: key), codingPath: path(for: key))
    }

    func decode(_ type: UInt8.Type, forKey key: Key) throws -> UInt8 {
        try FormDataScalar.parse(type, from: text(for: key), codingPath: path(for: key))
    }

    func decode(_ type: UInt16.Type, forKey key: Key) throws -> UInt16 {
        try FormDataScalar.parse(type, from: text(for: key), codingPath: path(for: key))
    }

    func decode(_ type: UInt32.Type, forKey key: Key) throws -> UInt32 {
        try FormDataScalar.parse(type, from: text(for: key), codingPath: path(for: key))
    }

    func decode(_ type: UInt64.Type, forKey key: Key) throws -> UInt64 {
        try FormDataScalar.parse(type, from: text(for: key), codingPath: path(for: key))
    }

    func decode<T: Decodable>(_ type: T.Type, forKey key: Key) throws -> T {
        let parts = try parts(for: key)
        if type == MultipartFile.self {
            return try requireFirst(parts, key: key) as! T
        }
        if type == [MultipartFile].self {
            return parts as! T
        }
        if type == Data.self {
            return try requireData(requireFirst(parts, key: key), key: key) as! T
        }
        if type == [Data].self {
            return try parts.map { try requireData($0, key: key) } as! T
        }
        if type == Date.self {
            return try FormDataScalar.parseDate(from: text(for: key), codingPath: path(for: key)) as! T
        }
        return try T(from: MultipartFormDecoder(storage: .parts(parts), codingPath: path(for: key), userInfo: userInfo))
    }

    func nestedContainer<NestedKey: CodingKey>(keyedBy type: NestedKey.Type, forKey key: Key) throws -> KeyedDecodingContainer<NestedKey> {
        throw DecodingError.typeMismatch(
            [String: [MultipartFile]].self,
            DecodingError.Context(codingPath: path(for: key), debugDescription: "Nested keyed multipart data is not supported")
        )
    }

    func nestedUnkeyedContainer(forKey key: Key) throws -> any UnkeyedDecodingContainer {
        MultipartFormUnkeyedDecodingContainer(values: try parts(for: key), codingPath: path(for: key), userInfo: userInfo)
    }

    func superDecoder() throws -> any Decoder {
        MultipartFormDecoder(storage: .dictionary(values), codingPath: codingPath, userInfo: userInfo)
    }

    func superDecoder(forKey key: Key) throws -> any Decoder {
        MultipartFormDecoder(storage: .parts(try parts(for: key)), codingPath: path(for: key), userInfo: userInfo)
    }

    private func path(for key: Key) -> [any CodingKey] {
        codingPath + [key]
    }

    private func parts(for key: Key) throws -> [MultipartFile] {
        guard let parts = values[key.stringValue] else {
            throw DecodingError.keyNotFound(
                key,
                DecodingError.Context(codingPath: codingPath, debugDescription: "Missing multipart field")
            )
        }
        return parts
    }

    private func requireFirst(_ parts: [MultipartFile], key: Key) throws -> MultipartFile {
        guard let part = parts.first else {
            throw DecodingError.valueNotFound(
                MultipartFile.self,
                DecodingError.Context(codingPath: path(for: key), debugDescription: "Multipart field has no parts")
            )
        }
        return part
    }

    private func requireData(_ part: MultipartFile, key: Key) throws -> Data {
        guard let data = part.data else {
            throw DecodingError.valueNotFound(
                Data.self,
                DecodingError.Context(codingPath: path(for: key), debugDescription: "Multipart part has no data")
            )
        }
        return data
    }

    private func text(for key: Key) throws -> String {
        let part = try requireFirst(parts(for: key), key: key)
        guard let text = multipartText(part) else {
            throw DecodingError.typeMismatch(
                String.self,
                DecodingError.Context(codingPath: path(for: key), debugDescription: "Expected a UTF-8 text multipart field")
            )
        }
        return text
    }
}
#endif
