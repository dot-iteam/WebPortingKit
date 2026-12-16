#if hasFeature(Embedded)
/// JSON values supported by the Embedded response builder.
public protocol HTTPJSONValue {
    func appendJSON(to bytes: inout [UInt8])
}

extension String: HTTPJSONValue {
    public func appendJSON(to bytes: inout [UInt8]) {
        let digits = Array("0123456789abcdef".utf8)
        bytes.append(34)
        for byte in utf8 {
            switch byte {
            case 34, 92: bytes.append(92); bytes.append(byte)
            case 0...31:
                bytes += [92, 117, 48, 48, digits[Int(byte >> 4)], digits[Int(byte & 15)]]
            default: bytes.append(byte)
            }
        }
        bytes.append(34)
    }
}

extension Bool: HTTPJSONValue {
    public func appendJSON(to bytes: inout [UInt8]) {
        bytes.append(contentsOf: (self ? "true" : "false").utf8)
    }
}

extension Int: HTTPJSONValue {
    public func appendJSON(to bytes: inout [UInt8]) { bytes.append(contentsOf: String(self).utf8) }
}

extension Array: HTTPJSONValue where Element: HTTPJSONValue {
    public func appendJSON(to bytes: inout [UInt8]) {
        bytes.append(91)
        for (index, value) in enumerated() {
            if index > 0 { bytes.append(44) }
            value.appendJSON(to: &bytes)
        }
        bytes.append(93)
    }
}

extension Dictionary: HTTPJSONValue where Key == String, Value: HTTPJSONValue {
    public func appendJSON(to bytes: inout [UInt8]) {
        bytes.append(123)
        for (index, pair) in enumerated() {
            if index > 0 { bytes.append(44) }
            pair.key.appendJSON(to: &bytes)
            bytes.append(58)
            pair.value.appendJSON(to: &bytes)
        }
        bytes.append(125)
    }
}

public func json<T: HTTPJSONValue>(_ value: T, status: HTTPResponseStatus = .ok, headers: HTTPHeaders = HTTPHeaders()) -> HTTPResponse {
    var bytes: [UInt8] = []
    value.appendJSON(to: &bytes)
    var response = HTTPResponse(status: status, headers: headers, body: HTTPBody(bytes: bytes))
    response.headers.replaceOrAdd(name: "content-type", value: "application/json; charset=utf-8")
    return response
}

public func json<T: HTTPJSONValue>(status: HTTPResponseStatus = .ok, headers: HTTPHeaders = HTTPHeaders(), content: () -> T) -> HTTPResponse {
    json(content(), status: status, headers: headers)
}
#endif
