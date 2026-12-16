func http1ConnectionOption(_ value: Substring) -> String {
    trimHTTPWhitespace(value).lowercased()
}

func trimHTTPWhitespace(_ value: Substring) -> String {
    var bytes = value.utf8[...]
    while let byte = bytes.first, byte == 32 || byte == 9 { bytes = bytes.dropFirst() }
    while let byte = bytes.last, byte == 32 || byte == 9 { bytes = bytes.dropLast() }
    return String(decoding: bytes, as: UTF8.self)
}
