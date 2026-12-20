/// Wire-level request-target forms. Values retain their original spelling and escaping.
/// Routing decides whether a syntactically valid target is supported by the application.
enum HTTP1RequestTarget: Sendable, Equatable {
    case origin(pathAndQuery: String)
    case absolute(scheme: String, authority: String, pathAndQuery: String)
    case authority(hostAndPort: String)
    case asterisk

    enum Failure: Error { case invalidTarget }

    init(_ value: String, method: HTTPMethod) throws(Failure) {
        guard Self.validURIBytes(value) else { throw Failure.invalidTarget }
        if method == .CONNECT {
            guard Self.validAuthority(value, requiresPort: true) else { throw Failure.invalidTarget }
            self = .authority(hostAndPort: value)
        } else if value == "*" {
            guard method == .OPTIONS else { throw Failure.invalidTarget }
            self = .asterisk
        } else if value.hasPrefix("/") {
            guard !value.contains("["), !value.contains("]") else { throw Failure.invalidTarget }
            self = .origin(pathAndQuery: value)
        } else {
            guard let colon = value.firstIndex(of: ":") else { throw Failure.invalidTarget }
            let scheme = String(value[..<colon]).lowercased()
            guard scheme == "http" || scheme == "https" else { throw Failure.invalidTarget }
            let suffix = value[value.index(after: colon)...]
            guard suffix.hasPrefix("//") else { throw Failure.invalidTarget }
            let remainder = suffix.dropFirst(2)
            let end = remainder.firstIndex(where: { $0 == "/" || $0 == "?" }) ?? remainder.endIndex
            let authority = String(remainder[..<end])
            guard Self.validAuthority(authority) else { throw Failure.invalidTarget }
            let pathAndQuery = String(remainder[end...])
            guard !pathAndQuery.contains("["), !pathAndQuery.contains("]") else { throw Failure.invalidTarget }
            self = .absolute(scheme: scheme, authority: authority, pathAndQuery: pathAndQuery)
        }
    }

    static func validAuthority(_ value: String, requiresPort: Bool = false) -> Bool {
        guard !value.isEmpty else { return false }
        let host: Substring
        let port: Substring?
        if value.hasPrefix("[") {
            guard let close = value.firstIndex(of: "]") else { return false }
            host = value[value.index(after: value.startIndex)..<close]
            // Six four-digit groups plus an IPv4 suffix occupy at most 45 bytes.
            guard host.utf8.count <= 45, validIPv6(String(host)) else { return false }
            let suffix = value[value.index(after: close)...]
            if suffix.isEmpty { port = nil }
            else {
                guard suffix.first == ":" else { return false }
                port = suffix.dropFirst()
            }
        } else {
            let parts = value.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
            guard parts.count <= 2, let first = parts.first, !first.isEmpty else { return false }
            host = first
            port = parts.count == 2 ? parts[1] : nil
            guard validURIBytes(String(host)), host.utf8.allSatisfy({ byte in
                switch byte {
                case 48...57, 65...90, 97...122, 45, 46, 95, 126, 37, 33, 36, 38, 39, 40, 41, 42, 43, 59, 61: true
                default: false
                }
            }) else { return false }
        }
        if let port {
            guard !port.isEmpty, port.utf8.allSatisfy({ (48...57).contains($0) }),
                  let number = UInt16(port), number > 0 else { return false }
        } else if requiresPort { return false }
        return true
    }

    private static func validURIBytes(_ value: String) -> Bool {
        let bytes = value.utf8
        var index = bytes.startIndex
        while index < bytes.endIndex {
            let byte = bytes[index]
            if byte == 37 {
                for _ in 0..<2 {
                    index = bytes.index(after: index)
                    guard index < bytes.endIndex, isHex(bytes[index]) else { return false }
                }
            } else {
                switch byte {
                case 48...57, 65...90, 97...122, 45, 46, 95, 126, 58, 47, 63, 91, 93, 64,
                     33, 36, 38, 39, 40, 41, 42, 43, 44, 59, 61: break
                default: return false
                }
            }
            index = bytes.index(after: index)
        }
        return !value.isEmpty
    }

    private static func validIPv6(_ value: String) -> Bool {
        // Count 16-bit groups, treating a terminal IPv4 address as two groups.
        let bytes = value.utf8
        var halves: [String] = []
        var start = bytes.startIndex
        var cursor = start
        while cursor != bytes.endIndex {
            let next = bytes.index(after: cursor)
            if bytes[cursor] == 58, next != bytes.endIndex, bytes[next] == 58 {
                guard halves.isEmpty else { return false }
                halves.append(String(decoding: bytes[start..<cursor], as: UTF8.self))
                cursor = bytes.index(after: next)
                start = cursor
            } else {
                cursor = next
            }
        }
        halves.append(String(decoding: bytes[start...], as: UTF8.self))
        var groups = 0
        for (halfIndex, half) in halves.enumerated() {
            if half.isEmpty { continue }
            let parts = half.split(separator: ":", omittingEmptySubsequences: false)
            for (index, part) in parts.enumerated() {
                if part.contains(".") {
                    guard halfIndex == halves.count - 1, index == parts.count - 1 else { return false }
                    let numbers = part.split(separator: ".", omittingEmptySubsequences: false)
                    guard numbers.count == 4, numbers.allSatisfy({ number in
                        !number.isEmpty && (number.count == 1 || number.first != "0") &&
                        number.utf8.allSatisfy({ (48...57).contains($0) }) && UInt8(number) != nil
                    }) else { return false }
                    groups += 2
                } else {
                    guard (1...4).contains(part.utf8.count), part.utf8.allSatisfy(isHex) else { return false }
                    groups += 1
                }
            }
        }
        return halves.count == 2 ? groups < 8 : groups == 8
    }

    private static func isHex(_ byte: UInt8) -> Bool {
        (48...57).contains(byte) || (65...70).contains(byte) || (97...102).contains(byte)
    }
}

extension HTTPRequestHead {
    /// Route absolute-form requests using the target authority and origin-form path.
    mutating func normalizeRequestTarget() throws(HTTP1RequestTarget.Failure) {
        if case .absolute(_, let authority, let path) = try HTTP1RequestTarget(uri, method: method) {
            headers.replaceOrAdd(name: "Host", value: authority)
            uri = path.isEmpty ? "/" : (path.hasPrefix("?") ? "/" + path : path)
        }
        if uri.utf8.contains(37), requestPath(uri) == nil {
            throw HTTP1RequestTarget.Failure.invalidTarget
        }
    }
}
