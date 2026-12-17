#if !hasFeature(Embedded)
//
//  Security.swift
//  WebPortingKit
//
//  Created by Dot iTeam on 2026-05-29.
//

import Foundation

/// A PEM-encoded TLS identity source.
public enum SecureServerIdentity: Sendable {
    /// Load PEM data from a filesystem path.
    case file(String)

    /// Load PEM data from a file URL.
    case url(URL)

    /// Load PEM data from memory.
    case data(Data)

    /// Loads PEM from an in-memory byte array.
    public static func bytes(_ bytes: [UInt8]) -> SecureServerIdentity {
        .data(Data(bytes))
    }
}

/// The private key and certificate chain used by a secure HTTP server.
public enum SecureIdentityPair: Sendable {
    /// A private key and certificate chain pair.
    case pair(privateKey: SecureServerIdentity, certificate: SecureServerIdentity)
}
#endif
