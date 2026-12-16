#if !hasFeature(Embedded)
import Foundation

struct MultipartFormSingleValueDecodingContainer: SingleValueDecodingContainer {
    let part: MultipartFile?
    let codingPath: [any CodingKey]
    let userInfo: [CodingUserInfoKey: Any]

    func decodeNil() -> Bool {
        part == nil
    }

    func decode(_ type: Bool.Type) throws -> Bool { try FormDataScalar.parse(type, from: text(), codingPath: codingPath) }
    func decode(_ type: String.Type) throws -> String { try text() }
    func decode(_ type: Double.Type) throws -> Double { try FormDataScalar.parse(type, from: text(), codingPath: codingPath) }
    func decode(_ type: Float.Type) throws -> Float { try FormDataScalar.parse(type, from: text(), codingPath: codingPath) }
    func decode(_ type: Int.Type) throws -> Int { try FormDataScalar.parse(type, from: text(), codingPath: codingPath) }
    func decode(_ type: Int8.Type) throws -> Int8 { try FormDataScalar.parse(type, from: text(), codingPath: codingPath) }
    func decode(_ type: Int16.Type) throws -> Int16 { try FormDataScalar.parse(type, from: text(), codingPath: codingPath) }
    func decode(_ type: Int32.Type) throws -> Int32 { try FormDataScalar.parse(type, from: text(), codingPath: codingPath) }
    func decode(_ type: Int64.Type) throws -> Int64 { try FormDataScalar.parse(type, from: text(), codingPath: codingPath) }
    func decode(_ type: UInt.Type) throws -> UInt { try FormDataScalar.parse(type, from: text(), codingPath: codingPath) }
    func decode(_ type: UInt8.Type) throws -> UInt8 { try FormDataScalar.parse(type, from: text(), codingPath: codingPath) }
    func decode(_ type: UInt16.Type) throws -> UInt16 { try FormDataScalar.parse(type, from: text(), codingPath: codingPath) }
    func decode(_ type: UInt32.Type) throws -> UInt32 { try FormDataScalar.parse(type, from: text(), codingPath: codingPath) }
    func decode(_ type: UInt64.Type) throws -> UInt64 { try FormDataScalar.parse(type, from: text(), codingPath: codingPath) }

    func decode<T: Decodable>(_ type: T.Type) throws -> T {
        let part = try requirePart()
        if type == MultipartFile.self {
            return part as! T
        }
        if type == Data.self {
            guard let data = part.data else {
                throw DecodingError.valueNotFound(Data.self, DecodingError.Context(codingPath: codingPath, debugDescription: "Multipart part has no data"))
            }
            return data as! T
        }
        if type == Date.self {
            return try FormDataScalar.parseDate(from: text(), codingPath: codingPath) as! T
        }
        return try T(from: MultipartFormDecoder(storage: .parts([part]), codingPath: codingPath, userInfo: userInfo))
    }

    private func requirePart() throws -> MultipartFile {
        guard let part else {
            throw DecodingError.valueNotFound(
                MultipartFile.self,
                DecodingError.Context(codingPath: codingPath, debugDescription: "Missing multipart part")
            )
        }
        return part
    }

    private func text() throws -> String {
        guard let text = multipartText(try requirePart()) else {
            throw DecodingError.typeMismatch(
                String.self,
                DecodingError.Context(codingPath: codingPath, debugDescription: "Expected a UTF-8 text multipart part")
            )
        }
        return text
    }
}

extension MultipartFile: Decodable {
    /// `MultipartFile` is only meaningful when decoded by ``MultipartFormDecoder``, which
    /// intercepts it directly. Reaching this initializer means an unsupported decoder.
    public init(from decoder: any Decoder) throws {
        throw DecodingError.typeMismatch(
            MultipartFile.self,
            DecodingError.Context(
                codingPath: decoder.codingPath,
                debugDescription: "MultipartFile can only be decoded with MultipartFormDecoder"
            )
        )
    }
}
#endif
