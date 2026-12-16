#if !hasFeature(Embedded)
import Foundation

enum HTTP2RequestFields {
    static func head(_ fields: HTTPHeaders) throws -> HTTPRequestHead {
        var pseudo: [String: String] = [:]
        var headers = HTTPHeaders()
        var regular = false
        for field in fields {
            guard !field.name.isEmpty,
                  !field.name.utf8.contains(where: { (65...90).contains($0) }),
                  field.value.utf8.allSatisfy({ $0 == 9 || ($0 >= 32 && $0 != 127) }),
                  field.value.first != " ", field.value.first != "\t",
                  field.value.last != " ", field.value.last != "\t" else { throw HTTP2Failure.protocolError }
            if field.name.hasPrefix(":") {
                guard !regular, [":method", ":path", ":scheme", ":authority", ":protocol"].contains(field.name), pseudo[field.name] == nil else {
                    throw HTTP2Failure.protocolError
                }
                pseudo[field.name] = field.value
            } else {
                regular = true
                guard field.name.utf8.allSatisfy(isHTTPTokenByte),
                      !["connection", "proxy-connection", "keep-alive", "transfer-encoding", "upgrade"].contains(field.name),
                      field.name != "te" || field.value == "trailers" else { throw HTTP2Failure.protocolError }
                headers.add(name: field.name, value: field.value)
            }
        }
        guard let method = pseudo[":method"], !method.isEmpty, method.utf8.allSatisfy(isHTTPTokenByte) else {
            throw HTTP2Failure.protocolError
        }
        let protocolName = pseudo[":protocol"]
        if let protocolName {
            guard method == "CONNECT", !protocolName.isEmpty,
                  protocolName.utf8.allSatisfy(isHTTPTokenByte),
                  pseudo[":authority"] != nil,
                  !headers.contains(name: "content-length") else { throw HTTP2Failure.protocolError }
        }
        let target: String
        if method == "CONNECT", protocolName == nil {
            guard pseudo[":scheme"] == nil, pseudo[":path"] == nil, let authority = pseudo[":authority"],
                  HTTP1RequestTarget.validAuthority(authority, requiresPort: true) else {
                throw HTTP2Failure.protocolError
            }
            target = authority
        } else {
            guard let path = pseudo[":path"], !path.isEmpty, path.hasPrefix("/") || (path == "*" && method == "OPTIONS"),
                  pseudo[":scheme"] == "https" else { throw HTTP2Failure.protocolError }
            target = path
        }
        // Apply the same URI grammar at both protocol boundaries before URL normalization.
        guard (try? HTTP1RequestTarget(target, method: protocolName == nil ? HTTPMethod(rawValue: method) : .GET)) != nil,
              headers["host"].count <= 1,
              headers["host"].allSatisfy({ HTTP1RequestTarget.validAuthority($0) }) else {
            throw HTTP2Failure.protocolError
        }
        if let authority = pseudo[":authority"] {
            guard HTTP1RequestTarget.validAuthority(authority), headers["host"].allSatisfy({ $0 == authority }) else { throw HTTP2Failure.protocolError }
            headers.replaceOrAdd(name: "host", value: authority)
        }
        if headers["cookie"].count > 1 { headers.replaceOrAdd(name: "cookie", value: headers["cookie"].joined(separator: "; ")) }
        let lengths = headers["content-length"]
        if !lengths.isEmpty {
            guard lengths.count == 1, let length = lengths.first, !length.isEmpty,
                  length.utf8.allSatisfy({ (48...57).contains($0) }), Int(length) != nil else { throw HTTP2Failure.protocolError }
        }
        var head = HTTPRequestHead(version: .http2, method: HTTPMethod(rawValue: method), uri: target, headers: headers)
        head.connectionProtocol = protocolName
        return head
    }
    static func trailers(_ fields: HTTPHeaders) throws -> HTTPHeaders {
        for field in fields {
            guard !field.name.isEmpty, field.name.utf8.allSatisfy(isHTTPTokenByte), field.name == field.name.lowercased(),
                  !["content-length", "host", "connection", "proxy-connection", "keep-alive", "transfer-encoding", "upgrade", "te"].contains(field.name),
                  field.value.first != " ", field.value.first != "\t",
                  field.value.last != " ", field.value.last != "\t",
                  field.value.utf8.allSatisfy({ $0 == 9 || ($0 >= 32 && $0 != 127) }) else { throw HTTP2Failure.protocolError }
        }
        return fields
    }
}
#endif
