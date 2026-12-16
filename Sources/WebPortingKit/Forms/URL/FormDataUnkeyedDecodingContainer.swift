#if !hasFeature(Embedded)
import Foundation

struct FormDataUnkeyedDecodingContainer: UnkeyedDecodingContainer {
    let values: [String]
    let codingPath: [any CodingKey]
    let userInfo: [CodingUserInfoKey: Any]
    var currentIndex = 0
    var count: Int? { values.count }
    var isAtEnd: Bool { currentIndex >= values.count }

    mutating func decodeNil() throws -> Bool {
        false
    }

    mutating func decode(_ type: Bool.Type) throws -> Bool {
        try decodeScalar(type)
    }

    mutating func decode(_ type: String.Type) throws -> String {
        try nextValue()
    }

    mutating func decode(_ type: Double.Type) throws -> Double {
        try decodeScalar(type)
    }

    mutating func decode(_ type: Float.Type) throws -> Float {
        try decodeScalar(type)
    }

    mutating func decode(_ type: Int.Type) throws -> Int {
        try decodeScalar(type)
    }

    mutating func decode(_ type: Int8.Type) throws -> Int8 {
        try decodeScalar(type)
    }

    mutating func decode(_ type: Int16.Type) throws -> Int16 {
        try decodeScalar(type)
    }

    mutating func decode(_ type: Int32.Type) throws -> Int32 {
        try decodeScalar(type)
    }

    mutating func decode(_ type: Int64.Type) throws -> Int64 {
        try decodeScalar(type)
    }

    mutating func decode(_ type: UInt.Type) throws -> UInt {
        try decodeScalar(type)
    }

    mutating func decode(_ type: UInt8.Type) throws -> UInt8 {
        try decodeScalar(type)
    }

    mutating func decode(_ type: UInt16.Type) throws -> UInt16 {
        try decodeScalar(type)
    }

    mutating func decode(_ type: UInt32.Type) throws -> UInt32 {
        try decodeScalar(type)
    }

    mutating func decode(_ type: UInt64.Type) throws -> UInt64 {
        try decodeScalar(type)
    }

    mutating func decode<T: Decodable>(_ type: T.Type) throws -> T {
        let value = try nextValue()
        let elementPath = codingPath + [FormDataIndexKey(intValue: currentIndex - 1)]
        if type == Date.self {
            return try FormDataScalar.parseDate(from: value, codingPath: elementPath) as! T
        }
        return try T(from: FormDataDecoder(storage: .values([value]), codingPath: elementPath, userInfo: userInfo))
    }

    mutating func nestedContainer<NestedKey: CodingKey>(keyedBy type: NestedKey.Type) throws -> KeyedDecodingContainer<NestedKey> {
        throw DecodingError.typeMismatch(
            [String: [String]].self,
            DecodingError.Context(codingPath: codingPath, debugDescription: "Nested keyed form data is not supported")
        )
    }

    mutating func nestedUnkeyedContainer() throws -> any UnkeyedDecodingContainer {
        throw DecodingError.typeMismatch(
            [String].self,
            DecodingError.Context(codingPath: codingPath, debugDescription: "Nested repeated form data is not supported")
        )
    }

    mutating func superDecoder() throws -> any Decoder {
        let value = try nextValue()
        return FormDataDecoder(storage: .values([value]), codingPath: codingPath, userInfo: userInfo)
    }

    private mutating func decodeScalar<T>(_ type: T.Type) throws -> T where T: LosslessStringConvertible {
        let index = currentIndex
        let value = try nextValue()
        return try FormDataScalar.parse(type, from: value, codingPath: codingPath + [FormDataIndexKey(intValue: index)])
    }

    private mutating func nextValue() throws -> String {
        guard !isAtEnd else {
            throw DecodingError.valueNotFound(
                String.self,
                DecodingError.Context(codingPath: codingPath, debugDescription: "No more form values")
            )
        }
        defer { currentIndex += 1 }
        return values[currentIndex]
    }
}
#endif
