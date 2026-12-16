#if !hasFeature(Embedded)
import Foundation

/// Centrally enforced before application middleware or endpoint execution.
public enum HTTPEndpointTransportPolicy: Sendable {
    /// Redirect plaintext requests with 307; return 503 if HTTPS is unavailable.
    case redirectToHTTPS
    /// Reject plaintext with 403. Never redirect or execute over HTTP.
    case httpsOnly
    /// Explicitly permit plaintext HTTP as well as valid HTTPS.
    case allowHTTP
    /// Redirect while HTTPS is available; permit HTTP when it is unavailable.
    case allowHTTPWhenHTTPSUnavailable
}

public struct HTTPTransportPolicy: Sendable {
    public var defaultPolicy: HTTPEndpointTransportPolicy
    private var rules: [Rule] = []

    private struct Rule: Sendable {
        let path: [String]
        let method: HTTPMethod?
        let includesSubpaths: Bool
        let policy: HTTPEndpointTransportPolicy
    }

    public init(defaultPolicy: HTTPEndpointTransportPolicy = .redirectToHTTPS) {
        self.defaultPolicy = defaultPolicy
    }

    /// Overrides the global policy. Matching uses the default router's normalized path.
    /// The longest path wins, then exact over prefix, then method-specific over any method.
    /// Repeating an identical selector replaces its previous policy.
    public mutating func endpoint(_ path: String, method: HTTPMethod? = nil,
                                  includingSubpaths: Bool = false, policy: HTTPEndpointTransportPolicy) throws {
        guard path.hasPrefix("/"), !path.contains("?"), !path.contains("#"),
              let components = requestPath(path)?.normalizedPath else {
            throw HTTPServerError.invalidConfiguration
        }
        rules.removeAll { $0.path == components && $0.method == method && $0.includesSubpaths == includingSubpaths }
        rules.append(Rule(path: components, method: method, includesSubpaths: includingSubpaths, policy: policy))
    }

    func policy(for head: HTTPRequestHead) -> HTTPEndpointTransportPolicy {
        guard let path = requestPath(head.uri)?.normalizedPath else { return .httpsOnly }
        let matches = rules.filter {
            ($0.method == nil || $0.method == head.method) &&
            ($0.includesSubpaths ? path.starts(with: $0.path) : path == $0.path)
        }
        return matches.max {
            if $0.path.count != $1.path.count { return $0.path.count < $1.path.count }
            if $0.includesSubpaths != $1.includesSubpaths { return $0.includesSubpaths }
            return $0.method == nil && $1.method != nil
        }?.policy ?? defaultPolicy
    }
}

/// Both listeners serve the same application. HTTPS is omitted when tlsIdentity is nil.
public struct HTTPServerConfiguration: Sendable {
    public var publicHost: String
    public var httpPort: Int?
    public var httpsPort: Int
    public var tlsIdentity: SecureIdentityPair?
    public var httpsMode: HTTPSProtocolMode
    public var transportPolicy: HTTPTransportPolicy

    public init(publicHost: String, httpPort: Int? = 80, httpsPort: Int = 443,
                tlsIdentity: SecureIdentityPair? = nil, httpsMode: HTTPSProtocolMode = .negotiated1to2,
                transportPolicy: HTTPTransportPolicy = .init()) {
        self.publicHost = publicHost
        self.httpPort = httpPort
        self.httpsPort = httpsPort
        self.tlsIdentity = tlsIdentity
        self.httpsMode = httpsMode
        self.transportPolicy = transportPolicy
    }

    func validate() throws {
        guard HTTP1RequestTarget.validAuthority(publicHost),
              !publicHost.contains("@"), !publicHost.contains("%"),
              (publicHost.hasPrefix("[") ? publicHost.hasSuffix("]") : !publicHost.contains(":")),
              (0...65535).contains(httpsPort),
              httpPort.map({ (0...65535).contains($0) }) ?? true,
              httpPort != nil || tlsIdentity != nil,
              tlsIdentity == nil || httpPort == nil || httpPort == 0 || httpPort != httpsPort else {
            throw HTTPServerError.invalidConfiguration
        }
    }
}

/// Readiness and certificate dates refer to the frozen identity loaded by this server run.
final class HTTPSAvailability: @unchecked Sendable {
    private let lock = NSLock()
    private var port: Int?
    let validity: TLSCertificateValidity?
    let now: @Sendable () -> Date

    init(validity: TLSCertificateValidity?, now: @escaping @Sendable () -> Date = { Date() }) {
        self.validity = validity
        self.now = now
    }

    func setPort(_ port: Int?) { lock.withLock { self.port = port } }
    var availablePort: Int? {
        guard validity?.contains(now()) == true else { return nil }
        return lock.withLock { port }
    }
}

struct HTTPTransportGate: Sendable {
    let policy: HTTPTransportPolicy
    let publicHost: String
    let isTLS: Bool
    let availability: HTTPSAvailability

    func response(for head: HTTPRequestHead) -> HTTPResponse? {
        let port = availability.availablePort
        if isTLS { return port == nil ? rejection(.serviceUnavailable) : nil }
        switch policy.policy(for: head) {
        case .httpsOnly: return rejection(.forbidden)
        case .allowHTTP: return nil
        case .allowHTTPWhenHTTPSUnavailable where port == nil: return nil
        case .redirectToHTTPS, .allowHTTPWhenHTTPSUnavailable:
            guard let port else { return rejection(.serviceUnavailable) }
            // Append a validated origin-form target to a trusted authority. Never use Host or Forwarded.
            guard head.uri.hasPrefix("/"), !head.uri.contains("#"),
                  (try? HTTP1RequestTarget(head.uri, method: head.method == .CONNECT ? .GET : head.method)) != nil else {
                return rejection(.badRequest)
            }
            let authority = port == 443 ? publicHost : "\(publicHost):\(port)"
            return HTTPResponse(status: .temporaryRedirect,
                                headers: ["location": "https://\(authority)\(head.uri)", "cache-control": "no-store"])
        }
    }

    private func rejection(_ status: HTTPResponseStatus) -> HTTPResponse {
        HTTPResponse(status: status, headers: ["cache-control": "no-store"])
    }
}
#endif
