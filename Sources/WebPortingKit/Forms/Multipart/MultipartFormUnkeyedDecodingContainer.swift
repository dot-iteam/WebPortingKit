#if !hasFeature(Embedded)
import Foundation

struct MultipartFormUnkeyedDecodingContainer: UnkeyedDecodingContainer {
    let parts: [MultipartFile]
    let codingPath: [any CodingKey]
    let userInfo: [CodingUserInfoKey: Any]
    var currentIndex = 0

    init(parts: [MultipartFile], codingPath: [any CodingKey], userInfo: [CodingUserInfoKey: Any]) {
        self.parts = parts
        self.codingPath = codingPath
        self.userInfo = userInfo
    }

    init(values: [MultipartFile], codingPath: [any CodingKey], userInfo: [CodingUserInfoKey: Any]) {
        self.init(parts: values, codingPath: codingPath, userInfo: userInfo)
    }

    var count: Int? { parts.count }
    var isAtEnd: Bool { currentIndex >= parts.count }

    mutating func decodeNil() throws -> Bool {
        false
    }

    mutating func decode(_ type: Bool.Type) throws -> Bool { try decodeScalar(type) }
    mutating func decode(_ type: String.Type) throws -> String { try text(for: nextPart()) }
    mutating func decode(_ type: Double.Type) throws -> Double { try decodeScalar(type) }
    mutating func decode(_ type: Float.Type) throws -> Float { try decodeScalar(type) }
    mutating func decode(_ type: Int.Type) throws -> Int { try decodeScalar(type) }
    mutating func decode(_ type: Int8.Type) throws -> Int8 { try decodeScalar(type) }
    mutating func decode(_ type: Int16.Type) throws -> Int16 { try decodeScalar(type) }
    mutating func decode(_ type: Int32.Type) throws -> Int32 { try decodeScalar(type) }
    mutating func decode(_ type: Int64.Type) throws -> Int64 { try decodeScalar(type) }
    mutating func decode(_ type: UInt.Type) throws -> UInt { try decodeScalar(type) }
    mutating func decode(_ type: UInt8.Type) throws -> UInt8 { try decodeScalar(type) }
    mutating func decode(_ type: UInt16.Type) throws -> UInt16 { try decodeScalar(type) }
    mutating func decode(_ type: UInt32.Type) throws -> UInt32 { try decodeScalar(type) }
    mutating func decode(_ type: UInt64.Type) throws -> UInt64 { try decodeScalar(type) }

    mutating func decode<T: Decodable>(_ type: T.Type) throws -> T {
        let part = try nextPart()
        let elementPath = codingPath + [FormDataIndexKey(intValue: currentIndex - 1)]
        if type == MultipartFile.self {
            return part as! T
        }
        if type == Data.self {
            guard let data = part.data else {
                throw DecodingError.valueNotFound(Data.self, DecodingError.Context(codingPath: elementPath, debugDescription: "Multipart part has no data"))
            }
            return data as! T
        }
        if type == Date.self {
            return try FormDataScalar.parseDate(from: text(for: part), codingPath: elementPath) as! T
        }
        return try T(from: MultipartFormDecoder(storage: .parts([part]), codingPath: elementPath, userInfo: userInfo))
    }

    mutating func nestedContainer<NestedKey: CodingKey>(keyedBy type: NestedKey.Type) throws -> KeyedDecodingContainer<NestedKey> {
        throw DecodingError.typeMismatch(
            [String: [MultipartFile]].self,
            DecodingError.Context(codingPath: codingPath, debugDescription: "Nested keyed multipart data is not supported")
        )
    }

    mutating func nestedUnkeyedContainer() throws -> any UnkeyedDecodingContainer {
        throw DecodingError.typeMismatch(
            [MultipartFile].self,
            DecodingError.Context(codingPath: codingPath, debugDescription: "Nested repeated multipart data is not supported")
        )
    }

    mutating func superDecoder() throws -> any Decoder {
        MultipartFormDecoder(storage: .parts([try nextPart()]), codingPath: codingPath, userInfo: userInfo)
    }

    private mutating func decodeScalar<T>(_ type: T.Type) throws -> T where T: LosslessStringConvertible {
        let index = currentIndex
        let part = try nextPart()
        return try FormDataScalar.parse(type, from: text(for: part), codingPath: codingPath + [FormDataIndexKey(intValue: index)])
    }

    private mutating func nextPart() throws -> MultipartFile {
        guard !isAtEnd else {
            throw DecodingError.valueNotFound(
                MultipartFile.self,
                DecodingError.Context(codingPath: codingPath, debugDescription: "No more multipart parts")
            )
        }
        defer { currentIndex += 1 }
        return parts[currentIndex]
    }

    private func text(for part: MultipartFile) throws -> String {
        guard let text = multipartText(part) else {
            throw DecodingError.typeMismatch(
                String.self,
                DecodingError.Context(codingPath: codingPath, debugDescription: "Expected a UTF-8 text multipart part")
            )
        }
        return text
    }
}
#endif
