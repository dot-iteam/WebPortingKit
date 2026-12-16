import Foundation
import Testing
@testable import WebPortingKit

@Suite("Decoder component contracts")
struct DecoderComponentTests {
    enum Key: String, CodingKey { case value, missing }
    private func part(_ text: String) -> MultipartFile {
        MultipartFile(headers: ["content-disposition": "form-data; name=\"value\""], data: Data(text.utf8))
    }

    @Test func decodeBoolAcrossContainers() throws {
        let field = part("true")
        let formKeyed = FormDataKeyedDecodingContainer<Key>(values: ["value": ["true"]], codingPath: [], userInfo: [:])
        let multipartKeyed = MultipartFormKeyedDecodingContainer<Key>(values: ["value": [field]], codingPath: [], userInfo: [:])
        var formArray = FormDataUnkeyedDecodingContainer(values: ["true"], codingPath: [], userInfo: [:])
        var multipartArray = MultipartFormUnkeyedDecodingContainer(parts: [field], codingPath: [], userInfo: [:])
        let formSingle = FormDataSingleValueDecodingContainer(value: "true", codingPath: [], userInfo: [:])
        let multipartSingle = MultipartFormSingleValueDecodingContainer(part: field, codingPath: [], userInfo: [:])
        #expect(try formKeyed.decode(Bool.self, forKey: .value) == true)
        #expect(try multipartKeyed.decode(Bool.self, forKey: .value) == true)
        #expect(try formArray.decode(Bool.self) == true)
        #expect(try multipartArray.decode(Bool.self) == true)
        #expect(try formSingle.decode(Bool.self) == true)
        #expect(try multipartSingle.decode(Bool.self) == true)
        #expect(formArray.isAtEnd && multipartArray.isAtEnd)
        #expect(formArray.currentIndex == 1 && multipartArray.currentIndex == 1)
        #expect(throws: DecodingError.self) { try formArray.decode(Bool.self) }
        #expect(throws: DecodingError.self) { try multipartArray.decode(Bool.self) }
    }

    @Test func decodeStringAcrossContainers() throws {
        let field = part("abc")
        let formKeyed = FormDataKeyedDecodingContainer<Key>(values: ["value": ["abc"]], codingPath: [], userInfo: [:])
        let multipartKeyed = MultipartFormKeyedDecodingContainer<Key>(values: ["value": [field]], codingPath: [], userInfo: [:])
        var formArray = FormDataUnkeyedDecodingContainer(values: ["abc"], codingPath: [], userInfo: [:])
        var multipartArray = MultipartFormUnkeyedDecodingContainer(parts: [field], codingPath: [], userInfo: [:])
        let formSingle = FormDataSingleValueDecodingContainer(value: "abc", codingPath: [], userInfo: [:])
        let multipartSingle = MultipartFormSingleValueDecodingContainer(part: field, codingPath: [], userInfo: [:])
        #expect(try formKeyed.decode(String.self, forKey: .value) == "abc")
        #expect(try multipartKeyed.decode(String.self, forKey: .value) == "abc")
        #expect(try formArray.decode(String.self) == "abc")
        #expect(try multipartArray.decode(String.self) == "abc")
        #expect(try formSingle.decode(String.self) == "abc")
        #expect(try multipartSingle.decode(String.self) == "abc")
        #expect(formArray.isAtEnd && multipartArray.isAtEnd)
        #expect(formArray.currentIndex == 1 && multipartArray.currentIndex == 1)
        #expect(throws: DecodingError.self) { try formArray.decode(String.self) }
        #expect(throws: DecodingError.self) { try multipartArray.decode(String.self) }
    }

    @Test func decodeDoubleAcrossContainers() throws {
        let field = part("1.25")
        let formKeyed = FormDataKeyedDecodingContainer<Key>(values: ["value": ["1.25"]], codingPath: [], userInfo: [:])
        let multipartKeyed = MultipartFormKeyedDecodingContainer<Key>(values: ["value": [field]], codingPath: [], userInfo: [:])
        var formArray = FormDataUnkeyedDecodingContainer(values: ["1.25"], codingPath: [], userInfo: [:])
        var multipartArray = MultipartFormUnkeyedDecodingContainer(parts: [field], codingPath: [], userInfo: [:])
        let formSingle = FormDataSingleValueDecodingContainer(value: "1.25", codingPath: [], userInfo: [:])
        let multipartSingle = MultipartFormSingleValueDecodingContainer(part: field, codingPath: [], userInfo: [:])
        #expect(try formKeyed.decode(Double.self, forKey: .value) == 1.25)
        #expect(try multipartKeyed.decode(Double.self, forKey: .value) == 1.25)
        #expect(try formArray.decode(Double.self) == 1.25)
        #expect(try multipartArray.decode(Double.self) == 1.25)
        #expect(try formSingle.decode(Double.self) == 1.25)
        #expect(try multipartSingle.decode(Double.self) == 1.25)
        #expect(formArray.isAtEnd && multipartArray.isAtEnd)
        #expect(formArray.currentIndex == 1 && multipartArray.currentIndex == 1)
        #expect(throws: DecodingError.self) { try formArray.decode(Double.self) }
        #expect(throws: DecodingError.self) { try multipartArray.decode(Double.self) }
    }

    @Test func decodeFloatAcrossContainers() throws {
        let field = part("1.25")
        let formKeyed = FormDataKeyedDecodingContainer<Key>(values: ["value": ["1.25"]], codingPath: [], userInfo: [:])
        let multipartKeyed = MultipartFormKeyedDecodingContainer<Key>(values: ["value": [field]], codingPath: [], userInfo: [:])
        var formArray = FormDataUnkeyedDecodingContainer(values: ["1.25"], codingPath: [], userInfo: [:])
        var multipartArray = MultipartFormUnkeyedDecodingContainer(parts: [field], codingPath: [], userInfo: [:])
        let formSingle = FormDataSingleValueDecodingContainer(value: "1.25", codingPath: [], userInfo: [:])
        let multipartSingle = MultipartFormSingleValueDecodingContainer(part: field, codingPath: [], userInfo: [:])
        #expect(try formKeyed.decode(Float.self, forKey: .value) == 1.25)
        #expect(try multipartKeyed.decode(Float.self, forKey: .value) == 1.25)
        #expect(try formArray.decode(Float.self) == 1.25)
        #expect(try multipartArray.decode(Float.self) == 1.25)
        #expect(try formSingle.decode(Float.self) == 1.25)
        #expect(try multipartSingle.decode(Float.self) == 1.25)
        #expect(formArray.isAtEnd && multipartArray.isAtEnd)
        #expect(formArray.currentIndex == 1 && multipartArray.currentIndex == 1)
        #expect(throws: DecodingError.self) { try formArray.decode(Float.self) }
        #expect(throws: DecodingError.self) { try multipartArray.decode(Float.self) }
    }

    @Test func decodeIntAcrossContainers() throws {
        let field = part("-42")
        let formKeyed = FormDataKeyedDecodingContainer<Key>(values: ["value": ["-42"]], codingPath: [], userInfo: [:])
        let multipartKeyed = MultipartFormKeyedDecodingContainer<Key>(values: ["value": [field]], codingPath: [], userInfo: [:])
        var formArray = FormDataUnkeyedDecodingContainer(values: ["-42"], codingPath: [], userInfo: [:])
        var multipartArray = MultipartFormUnkeyedDecodingContainer(parts: [field], codingPath: [], userInfo: [:])
        let formSingle = FormDataSingleValueDecodingContainer(value: "-42", codingPath: [], userInfo: [:])
        let multipartSingle = MultipartFormSingleValueDecodingContainer(part: field, codingPath: [], userInfo: [:])
        #expect(try formKeyed.decode(Int.self, forKey: .value) == -42)
        #expect(try multipartKeyed.decode(Int.self, forKey: .value) == -42)
        #expect(try formArray.decode(Int.self) == -42)
        #expect(try multipartArray.decode(Int.self) == -42)
        #expect(try formSingle.decode(Int.self) == -42)
        #expect(try multipartSingle.decode(Int.self) == -42)
        #expect(formArray.isAtEnd && multipartArray.isAtEnd)
        #expect(formArray.currentIndex == 1 && multipartArray.currentIndex == 1)
        #expect(throws: DecodingError.self) { try formArray.decode(Int.self) }
        #expect(throws: DecodingError.self) { try multipartArray.decode(Int.self) }
    }

    @Test func decodeInt8AcrossContainers() throws {
        let field = part("-128")
        let formKeyed = FormDataKeyedDecodingContainer<Key>(values: ["value": ["-128"]], codingPath: [], userInfo: [:])
        let multipartKeyed = MultipartFormKeyedDecodingContainer<Key>(values: ["value": [field]], codingPath: [], userInfo: [:])
        var formArray = FormDataUnkeyedDecodingContainer(values: ["-128"], codingPath: [], userInfo: [:])
        var multipartArray = MultipartFormUnkeyedDecodingContainer(parts: [field], codingPath: [], userInfo: [:])
        let formSingle = FormDataSingleValueDecodingContainer(value: "-128", codingPath: [], userInfo: [:])
        let multipartSingle = MultipartFormSingleValueDecodingContainer(part: field, codingPath: [], userInfo: [:])
        #expect(try formKeyed.decode(Int8.self, forKey: .value) == -128)
        #expect(try multipartKeyed.decode(Int8.self, forKey: .value) == -128)
        #expect(try formArray.decode(Int8.self) == -128)
        #expect(try multipartArray.decode(Int8.self) == -128)
        #expect(try formSingle.decode(Int8.self) == -128)
        #expect(try multipartSingle.decode(Int8.self) == -128)
        #expect(formArray.isAtEnd && multipartArray.isAtEnd)
        #expect(formArray.currentIndex == 1 && multipartArray.currentIndex == 1)
        #expect(throws: DecodingError.self) { try formArray.decode(Int8.self) }
        #expect(throws: DecodingError.self) { try multipartArray.decode(Int8.self) }
    }

    @Test func decodeInt16AcrossContainers() throws {
        let field = part("-32768")
        let formKeyed = FormDataKeyedDecodingContainer<Key>(values: ["value": ["-32768"]], codingPath: [], userInfo: [:])
        let multipartKeyed = MultipartFormKeyedDecodingContainer<Key>(values: ["value": [field]], codingPath: [], userInfo: [:])
        var formArray = FormDataUnkeyedDecodingContainer(values: ["-32768"], codingPath: [], userInfo: [:])
        var multipartArray = MultipartFormUnkeyedDecodingContainer(parts: [field], codingPath: [], userInfo: [:])
        let formSingle = FormDataSingleValueDecodingContainer(value: "-32768", codingPath: [], userInfo: [:])
        let multipartSingle = MultipartFormSingleValueDecodingContainer(part: field, codingPath: [], userInfo: [:])
        #expect(try formKeyed.decode(Int16.self, forKey: .value) == -32768)
        #expect(try multipartKeyed.decode(Int16.self, forKey: .value) == -32768)
        #expect(try formArray.decode(Int16.self) == -32768)
        #expect(try multipartArray.decode(Int16.self) == -32768)
        #expect(try formSingle.decode(Int16.self) == -32768)
        #expect(try multipartSingle.decode(Int16.self) == -32768)
        #expect(formArray.isAtEnd && multipartArray.isAtEnd)
        #expect(formArray.currentIndex == 1 && multipartArray.currentIndex == 1)
        #expect(throws: DecodingError.self) { try formArray.decode(Int16.self) }
        #expect(throws: DecodingError.self) { try multipartArray.decode(Int16.self) }
    }

    @Test func decodeInt32AcrossContainers() throws {
        let field = part("-2147483648")
        let formKeyed = FormDataKeyedDecodingContainer<Key>(values: ["value": ["-2147483648"]], codingPath: [], userInfo: [:])
        let multipartKeyed = MultipartFormKeyedDecodingContainer<Key>(values: ["value": [field]], codingPath: [], userInfo: [:])
        var formArray = FormDataUnkeyedDecodingContainer(values: ["-2147483648"], codingPath: [], userInfo: [:])
        var multipartArray = MultipartFormUnkeyedDecodingContainer(parts: [field], codingPath: [], userInfo: [:])
        let formSingle = FormDataSingleValueDecodingContainer(value: "-2147483648", codingPath: [], userInfo: [:])
        let multipartSingle = MultipartFormSingleValueDecodingContainer(part: field, codingPath: [], userInfo: [:])
        #expect(try formKeyed.decode(Int32.self, forKey: .value) == -2147483648)
        #expect(try multipartKeyed.decode(Int32.self, forKey: .value) == -2147483648)
        #expect(try formArray.decode(Int32.self) == -2147483648)
        #expect(try multipartArray.decode(Int32.self) == -2147483648)
        #expect(try formSingle.decode(Int32.self) == -2147483648)
        #expect(try multipartSingle.decode(Int32.self) == -2147483648)
        #expect(formArray.isAtEnd && multipartArray.isAtEnd)
        #expect(formArray.currentIndex == 1 && multipartArray.currentIndex == 1)
        #expect(throws: DecodingError.self) { try formArray.decode(Int32.self) }
        #expect(throws: DecodingError.self) { try multipartArray.decode(Int32.self) }
    }

    @Test func decodeInt64AcrossContainers() throws {
        let field = part("-9223372036854775808")
        let formKeyed = FormDataKeyedDecodingContainer<Key>(values: ["value": ["-9223372036854775808"]], codingPath: [], userInfo: [:])
        let multipartKeyed = MultipartFormKeyedDecodingContainer<Key>(values: ["value": [field]], codingPath: [], userInfo: [:])
        var formArray = FormDataUnkeyedDecodingContainer(values: ["-9223372036854775808"], codingPath: [], userInfo: [:])
        var multipartArray = MultipartFormUnkeyedDecodingContainer(parts: [field], codingPath: [], userInfo: [:])
        let formSingle = FormDataSingleValueDecodingContainer(value: "-9223372036854775808", codingPath: [], userInfo: [:])
        let multipartSingle = MultipartFormSingleValueDecodingContainer(part: field, codingPath: [], userInfo: [:])
        #expect(try formKeyed.decode(Int64.self, forKey: .value) == Int64.min)
        #expect(try multipartKeyed.decode(Int64.self, forKey: .value) == Int64.min)
        #expect(try formArray.decode(Int64.self) == Int64.min)
        #expect(try multipartArray.decode(Int64.self) == Int64.min)
        #expect(try formSingle.decode(Int64.self) == Int64.min)
        #expect(try multipartSingle.decode(Int64.self) == Int64.min)
        #expect(formArray.isAtEnd && multipartArray.isAtEnd)
        #expect(formArray.currentIndex == 1 && multipartArray.currentIndex == 1)
        #expect(throws: DecodingError.self) { try formArray.decode(Int64.self) }
        #expect(throws: DecodingError.self) { try multipartArray.decode(Int64.self) }
    }

    @Test func decodeUIntAcrossContainers() throws {
        let field = part("42")
        let formKeyed = FormDataKeyedDecodingContainer<Key>(values: ["value": ["42"]], codingPath: [], userInfo: [:])
        let multipartKeyed = MultipartFormKeyedDecodingContainer<Key>(values: ["value": [field]], codingPath: [], userInfo: [:])
        var formArray = FormDataUnkeyedDecodingContainer(values: ["42"], codingPath: [], userInfo: [:])
        var multipartArray = MultipartFormUnkeyedDecodingContainer(parts: [field], codingPath: [], userInfo: [:])
        let formSingle = FormDataSingleValueDecodingContainer(value: "42", codingPath: [], userInfo: [:])
        let multipartSingle = MultipartFormSingleValueDecodingContainer(part: field, codingPath: [], userInfo: [:])
        #expect(try formKeyed.decode(UInt.self, forKey: .value) == 42)
        #expect(try multipartKeyed.decode(UInt.self, forKey: .value) == 42)
        #expect(try formArray.decode(UInt.self) == 42)
        #expect(try multipartArray.decode(UInt.self) == 42)
        #expect(try formSingle.decode(UInt.self) == 42)
        #expect(try multipartSingle.decode(UInt.self) == 42)
        #expect(formArray.isAtEnd && multipartArray.isAtEnd)
        #expect(formArray.currentIndex == 1 && multipartArray.currentIndex == 1)
        #expect(throws: DecodingError.self) { try formArray.decode(UInt.self) }
        #expect(throws: DecodingError.self) { try multipartArray.decode(UInt.self) }
    }

    @Test func decodeUInt8AcrossContainers() throws {
        let field = part("255")
        let formKeyed = FormDataKeyedDecodingContainer<Key>(values: ["value": ["255"]], codingPath: [], userInfo: [:])
        let multipartKeyed = MultipartFormKeyedDecodingContainer<Key>(values: ["value": [field]], codingPath: [], userInfo: [:])
        var formArray = FormDataUnkeyedDecodingContainer(values: ["255"], codingPath: [], userInfo: [:])
        var multipartArray = MultipartFormUnkeyedDecodingContainer(parts: [field], codingPath: [], userInfo: [:])
        let formSingle = FormDataSingleValueDecodingContainer(value: "255", codingPath: [], userInfo: [:])
        let multipartSingle = MultipartFormSingleValueDecodingContainer(part: field, codingPath: [], userInfo: [:])
        #expect(try formKeyed.decode(UInt8.self, forKey: .value) == 255)
        #expect(try multipartKeyed.decode(UInt8.self, forKey: .value) == 255)
        #expect(try formArray.decode(UInt8.self) == 255)
        #expect(try multipartArray.decode(UInt8.self) == 255)
        #expect(try formSingle.decode(UInt8.self) == 255)
        #expect(try multipartSingle.decode(UInt8.self) == 255)
        #expect(formArray.isAtEnd && multipartArray.isAtEnd)
        #expect(formArray.currentIndex == 1 && multipartArray.currentIndex == 1)
        #expect(throws: DecodingError.self) { try formArray.decode(UInt8.self) }
        #expect(throws: DecodingError.self) { try multipartArray.decode(UInt8.self) }
    }

    @Test func decodeUInt16AcrossContainers() throws {
        let field = part("65535")
        let formKeyed = FormDataKeyedDecodingContainer<Key>(values: ["value": ["65535"]], codingPath: [], userInfo: [:])
        let multipartKeyed = MultipartFormKeyedDecodingContainer<Key>(values: ["value": [field]], codingPath: [], userInfo: [:])
        var formArray = FormDataUnkeyedDecodingContainer(values: ["65535"], codingPath: [], userInfo: [:])
        var multipartArray = MultipartFormUnkeyedDecodingContainer(parts: [field], codingPath: [], userInfo: [:])
        let formSingle = FormDataSingleValueDecodingContainer(value: "65535", codingPath: [], userInfo: [:])
        let multipartSingle = MultipartFormSingleValueDecodingContainer(part: field, codingPath: [], userInfo: [:])
        #expect(try formKeyed.decode(UInt16.self, forKey: .value) == 65535)
        #expect(try multipartKeyed.decode(UInt16.self, forKey: .value) == 65535)
        #expect(try formArray.decode(UInt16.self) == 65535)
        #expect(try multipartArray.decode(UInt16.self) == 65535)
        #expect(try formSingle.decode(UInt16.self) == 65535)
        #expect(try multipartSingle.decode(UInt16.self) == 65535)
        #expect(formArray.isAtEnd && multipartArray.isAtEnd)
        #expect(formArray.currentIndex == 1 && multipartArray.currentIndex == 1)
        #expect(throws: DecodingError.self) { try formArray.decode(UInt16.self) }
        #expect(throws: DecodingError.self) { try multipartArray.decode(UInt16.self) }
    }

    @Test func decodeUInt32AcrossContainers() throws {
        let field = part("4294967295")
        let formKeyed = FormDataKeyedDecodingContainer<Key>(values: ["value": ["4294967295"]], codingPath: [], userInfo: [:])
        let multipartKeyed = MultipartFormKeyedDecodingContainer<Key>(values: ["value": [field]], codingPath: [], userInfo: [:])
        var formArray = FormDataUnkeyedDecodingContainer(values: ["4294967295"], codingPath: [], userInfo: [:])
        var multipartArray = MultipartFormUnkeyedDecodingContainer(parts: [field], codingPath: [], userInfo: [:])
        let formSingle = FormDataSingleValueDecodingContainer(value: "4294967295", codingPath: [], userInfo: [:])
        let multipartSingle = MultipartFormSingleValueDecodingContainer(part: field, codingPath: [], userInfo: [:])
        #expect(try formKeyed.decode(UInt32.self, forKey: .value) == 4294967295)
        #expect(try multipartKeyed.decode(UInt32.self, forKey: .value) == 4294967295)
        #expect(try formArray.decode(UInt32.self) == 4294967295)
        #expect(try multipartArray.decode(UInt32.self) == 4294967295)
        #expect(try formSingle.decode(UInt32.self) == 4294967295)
        #expect(try multipartSingle.decode(UInt32.self) == 4294967295)
        #expect(formArray.isAtEnd && multipartArray.isAtEnd)
        #expect(formArray.currentIndex == 1 && multipartArray.currentIndex == 1)
        #expect(throws: DecodingError.self) { try formArray.decode(UInt32.self) }
        #expect(throws: DecodingError.self) { try multipartArray.decode(UInt32.self) }
    }

    @Test func decodeUInt64AcrossContainers() throws {
        let field = part("18446744073709551615")
        let formKeyed = FormDataKeyedDecodingContainer<Key>(values: ["value": ["18446744073709551615"]], codingPath: [], userInfo: [:])
        let multipartKeyed = MultipartFormKeyedDecodingContainer<Key>(values: ["value": [field]], codingPath: [], userInfo: [:])
        var formArray = FormDataUnkeyedDecodingContainer(values: ["18446744073709551615"], codingPath: [], userInfo: [:])
        var multipartArray = MultipartFormUnkeyedDecodingContainer(parts: [field], codingPath: [], userInfo: [:])
        let formSingle = FormDataSingleValueDecodingContainer(value: "18446744073709551615", codingPath: [], userInfo: [:])
        let multipartSingle = MultipartFormSingleValueDecodingContainer(part: field, codingPath: [], userInfo: [:])
        #expect(try formKeyed.decode(UInt64.self, forKey: .value) == UInt64.max)
        #expect(try multipartKeyed.decode(UInt64.self, forKey: .value) == UInt64.max)
        #expect(try formArray.decode(UInt64.self) == UInt64.max)
        #expect(try multipartArray.decode(UInt64.self) == UInt64.max)
        #expect(try formSingle.decode(UInt64.self) == UInt64.max)
        #expect(try multipartSingle.decode(UInt64.self) == UInt64.max)
        #expect(formArray.isAtEnd && multipartArray.isAtEnd)
        #expect(formArray.currentIndex == 1 && multipartArray.currentIndex == 1)
        #expect(throws: DecodingError.self) { try formArray.decode(UInt64.self) }
        #expect(throws: DecodingError.self) { try multipartArray.decode(UInt64.self) }
    }

    @Test("overflow and malformed values report errors", arguments: ["128", "-129", "9999999999999999999999999", "1.5", ""])
    func invalidInt8(_ value: String) throws {
        let form = FormDataSingleValueDecodingContainer(value: value, codingPath: [Key.value], userInfo: [:])
        let multipart = MultipartFormSingleValueDecodingContainer(part: part(value), codingPath: [Key.value], userInfo: [:])
        #expect(throws: DecodingError.self) { try form.decode(Int8.self) }
        #expect(throws: DecodingError.self) { try multipart.decode(Int8.self) }
    }

    @Test func missingValuesAndKeys() throws {
        let form = FormDataSingleValueDecodingContainer(value: nil, codingPath: [], userInfo: [:])
        let multipart = MultipartFormSingleValueDecodingContainer(part: nil, codingPath: [], userInfo: [:])
        #expect(form.decodeNil() && multipart.decodeNil())
        #expect(throws: DecodingError.self) { try form.decode(String.self) }
        #expect(throws: DecodingError.self) { try multipart.decode(String.self) }
        let keyed = FormDataKeyedDecodingContainer<Key>(values: ["value": []], codingPath: [], userInfo: [:])
        let multi = MultipartFormKeyedDecodingContainer<Key>(values: ["value": []], codingPath: [], userInfo: [:])
        #expect(keyed.contains(.value) && multi.contains(.value))
        #expect(!keyed.contains(.missing) && !multi.contains(.missing))
        #expect(Set(keyed.allKeys) == [.value] && Set(multi.allKeys) == [.value])
        #expect(try keyed.decodeNil(forKey: .missing))
        #expect(try multi.decodeNil(forKey: .missing))
        #expect(throws: DecodingError.self) { try keyed.decode(String.self, forKey: .value) }
        #expect(throws: DecodingError.self) { try multi.decode(String.self, forKey: .value) }
        #expect(throws: DecodingError.self) { try keyed.decode(Int.self, forKey: .missing) }
        #expect(throws: DecodingError.self) { try multi.decode(Int.self, forKey: .missing) }
    }

    @Test func datesAndBinaryParts() throws {
        let timestamp = "2024-01-01T00:00:00Z"
        let expected = Date(timeIntervalSince1970: 1704067200)
        let form = FormDataSingleValueDecodingContainer(value: timestamp, codingPath: [], userInfo: [:])
        let multi = MultipartFormSingleValueDecodingContainer(part: part(timestamp), codingPath: [], userInfo: [:])
        #expect(try form.decode(Date.self) == expected)
        #expect(try multi.decode(Date.self) == expected)
        var formArray = FormDataUnkeyedDecodingContainer(values: [timestamp], codingPath: [], userInfo: [:])
        var multiArray = MultipartFormUnkeyedDecodingContainer(parts: [part(timestamp)], codingPath: [], userInfo: [:])
        #expect(try formArray.decode(Date.self) == expected)
        #expect(try multiArray.decode(Date.self) == expected)
        #expect(throws: DecodingError.self) { try FormDataScalar.parseDate(from: "invalid", codingPath: []) }
        let binary = MultipartFile(headers: [:], data: Data([0xFF, 0]))
        let binaryContainer = MultipartFormSingleValueDecodingContainer(part: binary, codingPath: [], userInfo: [:])
        #expect(try binaryContainer.decode(Data.self) == Data([0xFF, 0]))
        #expect(try binaryContainer.decode(MultipartFile.self).data == binary.data)
        #expect(throws: DecodingError.self) { try binaryContainer.decode(String.self) }
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(MultipartFile.self, from: Data("{}".utf8)) }
    }

    @Test func keyedNestedAndSuperDecoders() throws {
        let form = FormDataKeyedDecodingContainer<Key>(values: ["value": ["1"]], codingPath: [], userInfo: [:])
        let multi = MultipartFormKeyedDecodingContainer<Key>(values: ["value": [part("1")]], codingPath: [], userInfo: [:])
        var formArray = try form.nestedUnkeyedContainer(forKey: .value)
        var multiArray = try multi.nestedUnkeyedContainer(forKey: .value)
        #expect(try formArray.decode(Int.self) == 1)
        #expect(try multiArray.decode(Int.self) == 1)
        #expect(throws: DecodingError.self) { try form.nestedUnkeyedContainer(forKey: .missing) }
        #expect(throws: DecodingError.self) { try multi.nestedUnkeyedContainer(forKey: .missing) }
        #expect(throws: DecodingError.self) { try form.nestedContainer(keyedBy: Key.self, forKey: .value) }
        #expect(throws: DecodingError.self) { try multi.nestedContainer(keyedBy: Key.self, forKey: .value) }
        let formSuper = try form.superDecoder().container(keyedBy: Key.self)
        let multiSuper = try multi.superDecoder().container(keyedBy: Key.self)
        #expect(try formSuper.decode(Int.self, forKey: .value) == 1)
        #expect(try multiSuper.decode(Int.self, forKey: .value) == 1)
        #expect(try form.superDecoder(forKey: .value).singleValueContainer().decode(Int.self) == 1)
        #expect(try multi.superDecoder(forKey: .value).singleValueContainer().decode(Int.self) == 1)
        #expect(throws: DecodingError.self) { try form.superDecoder(forKey: .missing) }
        #expect(throws: DecodingError.self) { try multi.superDecoder(forKey: .missing) }
    }

    @Test func nestedContainersAreExplicitlyUnsupported() throws {
        var form = FormDataUnkeyedDecodingContainer(values: ["1"], codingPath: [], userInfo: [:])
        var multi = MultipartFormUnkeyedDecodingContainer(parts: [part("1")], codingPath: [], userInfo: [:])
        #expect(try !form.decodeNil() && !multi.decodeNil())
        #expect(form.count == 1 && multi.count == 1)
        #expect(throws: DecodingError.self) { try form.nestedContainer(keyedBy: Key.self) }
        #expect(throws: DecodingError.self) { try multi.nestedContainer(keyedBy: Key.self) }
        #expect(throws: DecodingError.self) { try form.nestedUnkeyedContainer() }
        #expect(throws: DecodingError.self) { try multi.nestedUnkeyedContainer() }
        let formSuper = try form.superDecoder().singleValueContainer()
        let multiSuper = try multi.superDecoder().singleValueContainer()
        #expect(try formSuper.decode(Int.self) == 1)
        #expect(try multiSuper.decode(Int.self) == 1)
    }
}
