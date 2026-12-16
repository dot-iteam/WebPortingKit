/// Parses all `Cookie` headers into a dictionary of cookie name/value pairs.
///
/// Invalid cookie pairs are ignored. Later cookies with the same name replace earlier
/// values.
public func getRequestCookies(headers: HTTPHeaders) -> [String:String] {
    var cookies: [String: String] = [:]
    for header in headers["Cookie"] {
        for part in header.split(separator: ";") {
            guard let separator = part.firstIndex(of: "=") else { continue }
            let name = trimCookieWhitespace(part[..<separator])
            guard isValidCookieName(name) else { continue }
            var value = trimCookieWhitespace(part[part.index(after: separator)...])
            if value.count >= 2, value.first == "\"", value.last == "\"" {
                value = String(value.dropFirst().dropLast())
            }
            cookies[name] = value
        }
    }
    return cookies
}

private func trimCookieWhitespace(_ text: Substring) -> String {
    var value = text
    while value.first?.isWhitespace == true { value.removeFirst() }
    while value.last?.isWhitespace == true { value.removeLast() }
    return String(value)
}
