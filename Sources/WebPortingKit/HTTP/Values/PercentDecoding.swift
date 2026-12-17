/// A plus denotes a space only in form data. Reject malformed octets and invalid UTF-8.
func decodeHTTPComponent(_ component: String, plusAsSpace: Bool) -> String? {
    func hex(_ byte: UInt8) -> UInt8? {
        switch byte {
        case 48...57: return byte - 48
        case 65...70: return byte - 55
        case 97...102: return byte - 87
        default: return nil
        }
    }

    var input = component.utf8.makeIterator()
    var output: [UInt8] = []
    output.reserveCapacity(component.utf8.count)
    while let byte = input.next() {
        if byte == 37 {
            guard let first = input.next(), let high = hex(first),
                  let second = input.next(), let low = hex(second) else { return nil }
            output.append(high << 4 | low)
        } else {
            output.append(plusAsSpace && byte == 43 ? 32 : byte)
        }
    }
    return strictHTTPUTF8(output)
}

func strictHTTPUTF8<Bytes: Collection>(_ output: Bytes) -> String? where Bytes.Element == UInt8 {
    // Validate without Foundation's platform-specific removal of an initial BOM.
    let decoded = String(decoding: output, as: UTF8.self)
    return decoded.utf8.elementsEqual(output) ? decoded : nil
}
