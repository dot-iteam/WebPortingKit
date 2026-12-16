import _Concurrency
import WebPortingKit

private actor MemoryTransport: HTTP1Transport {
    private var pending: ArraySlice<HTTPBody>
    private var output = HTTPBody()
    private var closes = 0

    init(_ fragments: [String]) {
        pending = fragments.map { HTTPBody(string: $0) }[...]
    }

    func read(maximumBytes: Int) async -> HTTPBody? {
        guard let bytes = pending.popFirst() else { return nil }
        precondition(bytes.count <= maximumBytes)
        return bytes
    }

    func write(_ bytes: HTTPBody) async {
        precondition(closes == 0)
        output.append(bytes)
    }

    func close() async {
        precondition(!Task.isCancelled)
        closes += 1
    }

    func result() -> (String, Int) {
        (output.getString(at: 0, length: output.count) ?? "", closes)
    }
}

private enum SmokeFailure: Error {
    case handlerFailed
}

@main
struct Smoke {
    static func main() async throws {
        let utf8WithBOM = HTTPBody(bytes: [0xef, 0xbb, 0xbf, 65])
        precondition(utf8WithBOM.getString(at: 0, length: utf8WithBOM.count) == "A")
        let malformedUTF8 = HTTPBody(bytes: [0xff])
        precondition(malformedUTF8.getString(at: 0, length: 1) == nil)

        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask { try await chunkedRequest() }
            group.addTask { try await headRequest() }
            group.addTask { try await rejectsAmbiguousFraming() }
            group.addTask { try await rejectsOversizedBody() }
            group.addTask { try await rejectsExpectationWithoutReadingBody() }
            group.addTask { try await closesOnCancellation() }
            try await group.waitForAll()
        }

        let transport = MemoryTransport(["GET / HTTP/1.1\r\nHost: example.test\r\n\r\n"])
        let failingTask = Task {
            try await HTTP1Connection.serve(transport) { _ in throw SmokeFailure.handlerFailed }
        }
        do {
            try await failingTask.value
            preconditionFailure("The throwing task succeeded")
        } catch SmokeFailure.handlerFailed {
            let result = await transport.result()
            precondition(result == ("", 1))
        }
        do {
            try await withThrowingTaskGroup(of: Void.self) { group in
                group.addTask { throw SmokeFailure.handlerFailed }
                try await group.waitForAll()
            }
            preconditionFailure("The throwing task group succeeded")
        } catch SmokeFailure.handlerFailed {}

        print("WebPortingKit HTTP/1 and throwing concurrency checks passed")
    }

    private static func chunkedRequest() async throws {
        let transport = MemoryTransport([
            "POST /echo HTTP/1.1\r\nHost: [::1]:8080\r\nTransfer-Encoding: chunked\r",
            "\n\r\n3\r\na", "bc\r\n0\r\nDigest: example\r\n\r\n"
        ])
        try await HTTP1Connection.serve(transport) { request in
            precondition(request.head.method == .POST && request.head.uri == "/echo")
            precondition(request.trailers.first(name: "digest") == "example")
            return .init(headers: ["Content-Type": "application/octet-stream"], body: request.body)
        }
        let result = await transport.result()
        let expected = "HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\n"
            + "Content-Length: 3\r\nConnection: close\r\n\r\nabc"
        precondition(result == (expected, 1))
    }

    private static func headRequest() async throws {
        let transport = MemoryTransport(["HEAD / HTTP/1.0\r\n\r\n"])
        try await HTTP1Connection.serve(transport) { _ in .init(body: HTTPBody(string: "AB")) }
        let result = await transport.result()
        precondition(result == ("HTTP/1.0 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\n", 1))
    }

    private static func rejectsAmbiguousFraming() async throws {
        let transport = MemoryTransport([
            "POST / HTTP/1.1\r\nHost: example.test\r\nContent-Length: 4\r\nTransfer-Encoding: chunked\r\n\r\n"
        ])
        do {
            try await HTTP1Connection.serve(transport) { _ in preconditionFailure("Request must be rejected") }
            preconditionFailure("Ambiguous framing was accepted")
        } catch {
            let result = await transport.result()
            precondition(result == ("", 1))
        }
    }

    private static func closesOnCancellation() async throws {
        let transport = MemoryTransport(["GET / HTTP/1.1\r\nHost: example.test\r\n\r\n"])
        do {
            try await withThrowingTaskGroup(of: Void.self) { group in
                group.cancelAll()
                group.addTask {
                    try await HTTP1Connection.serve(transport) { _ in
                        preconditionFailure("Cancelled handler ran")
                    }
                }
                try await group.waitForAll()
            }
            preconditionFailure("Cancellation did not propagate")
        } catch HTTP1Connection.Failure.cancelled {
            let result = await transport.result()
            precondition(result == ("", 1))
        }
    }

    private static func rejectsOversizedBody() async throws {
        let transport = MemoryTransport([
            "POST / HTTP/1.1\r\nHost: example.test\r\nContent-Length: 3\r\n\r\nabc"
        ])
        do {
            try await HTTP1Connection.serve(transport, maximumBodyBytes: 2) { _ in
                preconditionFailure("Oversized handler ran")
            }
            preconditionFailure("Oversized request was accepted")
        } catch {
            let result = await transport.result()
            precondition(result == ("", 1))
        }
    }

    private static func rejectsExpectationWithoutReadingBody() async throws {
        let transport = MemoryTransport([
            "POST / HTTP/1.1\r\nHost: example.test\r\nContent-Length: 3\r\nExpect: 100-continue\r\n\r\n"
        ])
        try await HTTP1Connection.serve(transport) { _ in preconditionFailure("Handler ran before the body arrived") }
        let result = await transport.result()
        precondition(result == ("HTTP/1.1 417 Expectation Failed\r\nContent-Length: 0\r\nConnection: close\r\n\r\n", 1))
    }
}
