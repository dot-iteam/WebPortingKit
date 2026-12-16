#if !hasFeature(Embedded)
import Foundation

enum FormDataScalar {
    static func parse<T>(_ type: T.Type, from value: String, codingPath: [any CodingKey]) throws -> T where T: LosslessStringConvertible {
        guard let parsed = T(value) else {
            throw DecodingError.typeMismatch(
                type,
                DecodingError.Context(codingPath: codingPath, debugDescription: "Expected \(type) compatible form value")
            )
        }
        return parsed
    }

    static func parseDate(from value: String, codingPath: [any CodingKey]) throws -> Date {
        guard let date = ISO8601DateFormatter().date(from: value) else {
            throw DecodingError.typeMismatch(
                Date.self,
                DecodingError.Context(codingPath: codingPath, debugDescription: "Expected ISO 8601 date form value")
            )
        }
        return date
    }
}

struct FormDataIndexKey: CodingKey {
    let intValue: Int?
    let stringValue: String

    init(intValue: Int) {
        self.intValue = intValue
        self.stringValue = "Index \(intValue)"
    }

    init?(stringValue: String) {
        return nil
    }
}
#endif
