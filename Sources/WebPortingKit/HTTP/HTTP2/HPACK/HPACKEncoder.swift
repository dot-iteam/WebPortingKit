#if !hasFeature(Embedded)
import Foundation

/// Stateless literal encoding avoids cross-request dynamic-table disclosure.
enum HPACKEncoder {
    static func encode(_ headers: HTTPHeaders) -> Data {
        var output = Data()
        for field in headers {
            let name = field.name.lowercased()
            if let index = HPACKTables.fields.firstIndex(where: { $0.0 == name && $0.1 == field.value }) {
                integer(index + 1, prefix: 7, marker: 0x80, into: &output)
            } else {
                let index = HPACKTables.fields.firstIndex(where: { $0.0 == name }).map { $0 + 1 } ?? 0
                integer(index, prefix: 4, marker: 0x10, into: &output)
                if index == 0 { string(name, into: &output) }
                string(field.value, into: &output)
            }
        }
        return output
    }
    private static func string(_ value: String, into output: inout Data) {
        integer(value.utf8.count, prefix: 7, marker: 0, into: &output)
        output.append(contentsOf: value.utf8)
    }
    private static func integer(_ value: Int, prefix: Int, marker: UInt8, into output: inout Data) {
        let mask = (1 << prefix) - 1
        if value < mask { output.append(marker | UInt8(value)); return }
        output.append(marker | UInt8(mask))
        var remaining = value - mask
        while remaining >= 128 { output.append(UInt8(remaining & 0x7f) | 0x80); remaining >>= 7 }
        output.append(UInt8(remaining))
    }
}
#endif
