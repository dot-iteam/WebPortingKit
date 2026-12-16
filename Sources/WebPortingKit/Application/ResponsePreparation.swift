/// Validate application output before it reaches either wire encoder.
func prepareHTTPResponse(_ response: inout HTTPResponse, method: HTTPMethod, version: HTTPVersion) {
    // The application API returns one final response; it cannot emit interim
    // responses followed by a final status or perform a protocol upgrade.
    guard (200...599).contains(response.status.code),
          validResponseHeaders(response.headers),
          response.trailers.map(validResponseHeaders) ?? true,
          response.status.reasonPhrase.utf8.allSatisfy({ $0 >= 0x20 && $0 != 0x7F }) else {
        response = HTTPResponse(status: .internalServerError, headers: HTTPHeaders([("content-length", "0")]))
        return
    }

    // The framework owns framing for buffered and unknown-length streaming responses.
    response.headers.remove(name: "transfer-encoding")
    if response.status == .resetContent {
        response.body = nil
        response.trailers = nil
        response.headers.replaceOrAdd(name: "content-length", value: "0")
        return
    }
    let forbidsBody = response.status == .noContent || response.status == .notModified
    if forbidsBody {
        response.body = nil
        response.trailers = nil
        if response.status != .notModified {
            response.headers.remove(name: "content-length")
        }
        return
    }

    #if !hasFeature(Embedded)
    if response.bodyStream != nil {
        response.headers.remove(name: "content-length")
        if method == .HEAD {
            response.body = nil
            response.trailers = nil
        } else if version.major == 1 {
            if version.minor >= 1 {
                response.headers.replaceOrAdd(name: "transfer-encoding", value: "chunked")
            } else {
                response.headers.replaceOrAdd(name: "connection", value: "close")
                response.trailers = nil
            }
        }
        return
    }
    #endif
    if let body = response.body {
        response.headers.replaceOrAdd(name: "content-length", value: String(body.readableBytes))
    } else if method != .HEAD || !response.headers.contains(name: "content-length") {
        response.headers.replaceOrAdd(name: "content-length", value: "0")
    }
    if method == .HEAD {
        response.body = nil
        response.trailers = nil
    } else if version.major == 1, response.trailers != nil {
        // HTTP/1 trailers require chunked framing, never Content-Length.
        if version.minor >= 1 {
            response.headers.remove(name: "content-length")
            response.headers.replaceOrAdd(name: "transfer-encoding", value: "chunked")
        } else {
            // HTTP/1.0 cannot carry trailers or chunked transfer coding.
            response.trailers = nil
        }
    }
}

private func validResponseHeaders(_ headers: HTTPHeaders) -> Bool {
    headers.allSatisfy { name, value in
        !name.isEmpty && name.utf8.allSatisfy(isHTTPTokenByte)
            && value.utf8.allSatisfy { $0 == 0x09 || ($0 >= 0x20 && $0 != 0x7F) }
    }
}
