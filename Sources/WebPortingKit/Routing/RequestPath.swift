/// Decode origin-form paths identically for policy, admission and dispatch.
/// Split before decoding so escaped slashes and question marks remain data.
/// Invalid UTF-8 must never turn into an empty or replacement-character route.
func requestPath(_ uri: String) -> [String]? {
    let path = uri.prefix { $0 != "?" }
    var result = path.hasPrefix("/") ? ["/"] : []
    for component in path.split(separator: "/") {
        let value = String(component)
        if value.utf8.contains(37) {
            guard let decoded = decodeHTTPComponent(value, plusAsSpace: false) else { return nil }
            result.append(decoded)
        } else {
            result.append(value)
        }
    }
    return result
}
