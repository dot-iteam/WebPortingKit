#if !hasFeature(Embedded)
import Foundation

/// Owns the HTTP framing boundary; live endpoints never write their own 101.
enum HTTP1UpgradeHandshake {
    static func encode(_ upgrade: HTTPConnectionUpgrade, request: HTTPRequestHead,
                       limits: HTTPServerLimits) throws -> Data {
        let name = upgrade.protocolName
        let parts = name.split(separator: "/", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count),
              parts.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy(isHTTPTokenByte) }),
              request.version == .http1_1, request.method != .CONNECT,
              request.method != .HEAD else { throw HTTPConnectionStreamError.invalidUpgrade }
        let connectionOptions = request.headers["connection"].flatMap { $0.split(separator: ",") }
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        let offered = request.headers["upgrade"].flatMap { $0.split(separator: ",") }
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard connectionOptions.contains("upgrade"), !connectionOptions.contains("close"),
              offered.contains(name) else { throw HTTPConnectionStreamError.invalidUpgrade }
        var fields = upgrade.headers
        // Endpoint code may add protocol-specific fields, but cannot override framing.
        guard !fields.contains(name: "content-length"), !fields.contains(name: "transfer-encoding"),
              !fields.contains(name: "trailer"), !fields.contains(name: "connection"),
              !fields.contains(name: "upgrade") else { throw HTTPConnectionStreamError.invalidUpgrade }
        fields.add(name: "Connection", value: "Upgrade")
        fields.add(name: "Upgrade", value: name)
        guard limits.accepts(fields) else { throw HTTPConnectionStreamError.invalidUpgrade }
        var output = Data("HTTP/1.1 101 Switching Protocols\r\n".utf8)
        for field in fields {
            guard !field.name.isEmpty, field.name.utf8.allSatisfy(isHTTPTokenByte),
                  field.value.unicodeScalars.allSatisfy({ $0.value == 9 || (32...126).contains($0.value) || (128...255).contains($0.value) })
            else { throw HTTPConnectionStreamError.invalidUpgrade }
            output.append(contentsOf: field.name.utf8)
            output.append(contentsOf: [58, 32])
            output.append(contentsOf: field.value.unicodeScalars.map { UInt8($0.value) })
            output.append(contentsOf: [13, 10])
            guard output.count <= limits.maximumHeaderBytes - 2 else { throw HTTPConnectionStreamError.invalidUpgrade }
        }
        output.append(contentsOf: [13, 10])
        return output
    }
}
#endif
