#if !hasFeature(Embedded)
//
//  Encoding.swift
//  WebPortingKit
//
//  Created by Dot iTeam on 2026-05-29.
//

import Foundation

/// Decodes an `application/x-www-form-urlencoded` body into a `Decodable` value.
///
/// The parser follows form-url-encoded rules: `+` represents a space and percent
/// escapes are decoded strictly. Repeated field names decode as arrays when the
/// target property requests an array.
///
/// - Parameters:
///   - type: The expected Swift model type.
///   - string: The raw form-url-encoded body.
/// - Returns: The decoded value, or `nil` when parsing or decoding fails.
public func decodeFormURL<Target: Decodable>(_ type: Target.Type, _ string: String) -> Target? {
    guard let values = parseValidFormURLValues(string) else {
        return nil
    }
    return try? FormDataDecoding(values: values).decode(Target.self)
}

#endif

/// Parses an `application/x-www-form-urlencoded` string into form fields.
///
/// `+` is decoded as a space and percent escapes are resolved. Repeated field names
/// accumulate into the value array, preserving their order. Use this to obtain the
/// raw `[field: [values]]` map — for example, to drive ``FormDataDecoding`` directly.
///
/// Malformed percent escapes are rejected and return an empty map. Use
/// `decodeFormURL` when callers need a `nil` result for malformed input.
///
/// - Parameter string: The raw form-url-encoded body.
/// - Returns: Each field name mapped to its ordered list of decoded string values.
public func parseFormURLValues(_ string: String) -> [String: [String]] {
    parseValidFormURLValues(string) ?? [:]
}

private func parseValidFormURLValues(_ string: String) -> [String: [String]]? {
    var values = [String: [String]]()
    let entries = string.split(separator: "&", omittingEmptySubsequences: false)

    for entry in entries where !entry.isEmpty {
        let pair = entry.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
        guard let rawName = pair.first,
              let name = decodeFormURLComponent(String(rawName)) else {
            return nil
        }

        let rawValue = pair.count > 1 ? String(pair[1]) : ""
        guard let value = decodeFormURLComponent(rawValue) else {
            return nil
        }

        values[name, default: []].append(value)
    }

    return values
}

private func decodeFormURLComponent(_ component: String) -> String? {
    decodeHTTPComponent(component, plusAsSpace: true)
}
