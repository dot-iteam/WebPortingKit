#if !hasFeature(Embedded)
import Foundation

/// Reads only X.509 validity dates. Platform TLS still validates certificates and keys.
struct TLSCertificateValidity: Sendable {
    let notBefore: Date
    let notAfter: Date

    func contains(_ date: Date) -> Bool { date >= notBefore && date < notAfter }

    static func load(_ pem: Data) throws -> Self {
        let blocks = try PEMDocument(pem).blocks
        guard !blocks.isEmpty else { throw HTTPServerError.invalidConfiguration }
        var start = Date.distantPast
        var end = Date.distantFuture
        for block in blocks {
            guard block.label == "CERTIFICATE" else { throw HTTPServerError.invalidConfiguration }
            let certificate = try DERFields.sequence(block.data)
            guard certificate.count == 3, certificate[0].tag == 0x30 else { throw HTTPServerError.invalidConfiguration }
            let fields = try DERFields.contents(certificate[0].data)
            let offset = fields.first?.tag == 0xa0 ? 1 : 0
            guard fields.count > offset + 3, fields[offset + 3].tag == 0x30 else { throw HTTPServerError.invalidConfiguration }
            let dates = try DERFields.contents(fields[offset + 3].data)
            guard dates.count == 2 else { throw HTTPServerError.invalidConfiguration }
            let before = try date(dates[0])
            let after = try date(dates[1])
            guard before < after else { throw HTTPServerError.invalidConfiguration }
            start = max(start, before)
            end = min(end, after)
        }
        return Self(notBefore: start, notAfter: end)
    }

    static func date(_ field: DERFields.Field) throws -> Date {
        let bytes = Array(field.data)
        let yearLength: Int
        switch field.tag {
        case 0x17: yearLength = 2
        case 0x18: yearLength = 4
        default: throw HTTPServerError.invalidConfiguration
        }
        guard bytes.count == yearLength + 11, bytes.last == 90,
              bytes.dropLast().allSatisfy({ (48...57).contains($0) }) else { throw HTTPServerError.invalidConfiguration }
        func number(_ offset: Int, _ length: Int = 2) -> Int {
            bytes[offset..<(offset + length)].reduce(0) { $0 * 10 + Int($1 - 48) }
        }
        var year = number(0, yearLength)
        if yearLength == 2 { year += year >= 50 ? 1900 : 2000 }
        var calendar = Calendar(identifier: .gregorian)
        guard let utc = TimeZone(secondsFromGMT: 0) else { throw HTTPServerError.invalidConfiguration }
        calendar.timeZone = utc
        let components = DateComponents(year: year, month: number(yearLength), day: number(yearLength + 2),
                                        hour: number(yearLength + 4), minute: number(yearLength + 6), second: number(yearLength + 8))
        guard year > 0, let value = calendar.date(from: components),
              calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: value) == components else {
            throw HTTPServerError.invalidConfiguration
        }
        return value
    }
}
#endif
