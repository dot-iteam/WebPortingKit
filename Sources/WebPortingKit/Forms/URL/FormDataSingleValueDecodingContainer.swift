#if !hasFeature(Embedded)
import Foundation

struct FormDataSingleValueDecodingContainer: SingleValueDecodingContainer {
    let value: String?
    let codingPath: [any CodingKey]
    let userInfo: [CodingUserInfoKey: Any]

    func decodeNil() -> Bool {
        value == nil
    }

    func decode(_ type: Bool.Type) throws -> Bool {
        try FormDataScalar.parse(type, from: rawValue(), codingPath: codingPath)
    }

    func decode(_ type: String.Type) throws -> String {
        try rawValue()
    }

    func decode(_ type: Double.Type) throws -> Double {
        try FormDataScalar.parse(type, from: rawValue(), codingPath: codingPath)
    }

    func decode(_ type: Float.Type) throws -> Float {
        try FormDataScalar.parse(type, from: rawValue(), codingPath: codingPath)
    }

    func decode(_ type: Int.Type) throws -> Int {
        try FormDataScalar.parse(type, from: rawValue(), codingPath: codingPath)
    }

    func decode(_ type: Int8.Type) throws -> Int8 {
        try FormDataScalar.parse(type, from: rawValue(), codingPath: codingPath)
    }

    func decode(_ type: Int16.Type) throws -> Int16 {
        try FormDataScalar.parse(type, from: rawValue(), codingPath: codingPath)
    }

    func decode(_ type: Int32.Type) throws -> Int32 {
        try FormDataScalar.parse(type, from: rawValue(), codingPath: codingPath)
    }

    func decode(_ type: Int64.Type) throws -> Int64 {
        try FormDataScalar.parse(type, from: rawValue(), codingPath: codingPath)
    }

    func decode(_ type: UInt.Type) throws -> UInt {
        try FormDataScalar.parse(type, from: rawValue(), codingPath: codingPath)
    }

    func decode(_ type: UInt8.Type) throws -> UInt8 {
        try FormDataScalar.parse(type, from: rawValue(), codingPath: codingPath)
    }

    func decode(_ type: UInt16.Type) throws -> UInt16 {
        try FormDataScalar.parse(type, from: rawValue(), codingPath: codingPath)
    }

    func decode(_ type: UInt32.Type) throws -> UInt32 {
        try FormDataScalar.parse(type, from: rawValue(), codingPath: codingPath)
    }

    func decode(_ type: UInt64.Type) throws -> UInt64 {
        try FormDataScalar.parse(type, from: rawValue(), codingPath: codingPath)
    }

    func decode<T: Decodable>(_ type: T.Type) throws -> T {
        if type == Date.self {
            return try FormDataScalar.parseDate(from: rawValue(), codingPath: codingPath) as! T
        }
        return try T(from: FormDataDecoder(storage: .values([rawValue()]), codingPath: codingPath, userInfo: userInfo))
    }

    private func rawValue() throws -> String {
        guard let value else {
            throw DecodingError.valueNotFound(
                String.self,
                DecodingError.Context(codingPath: codingPath, debugDescription: "Missing form value")
            )
        }
        return value
    }
}
#endif
