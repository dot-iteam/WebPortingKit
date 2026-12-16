import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if os(Linux)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif
import Testing
@testable import WebPortingKit

let nativeSocketVariants = [false] + {
    #if os(Linux) || canImport(Darwin)
    return [true]
    #else
    return []
    #endif
}()

private func makeTestListener(posix: Bool) throws -> any NativeListener {
    #if os(Linux) || canImport(Darwin)
    if posix { return POSIXSocketListener() }
    #endif
    return try makeNativeListener()
}

@Suite("Native HTTP/1 integration", .timeLimit(.minutes(1)))
struct NativeServerTests {
    private enum TestFailure: Error { case startupTimeout }

    func withServer(
        app: HTTPApplication<DefaultHTTPRoutingHandler>, posix: Bool,
        limits: HTTPServerLimits = .init(),
        body: (Int, NativeHTTPServerBackend<DefaultHTTPRoutingHandler>) async throws -> Void
    ) async throws {
        let backend = NativeHTTPServerBackend(identity: .http, app: app, limits: limits,
                                               listenerFactory: { try makeTestListener(posix: posix) })
        let run = Task { try await backend.start(host: "127.0.0.1", port: 0) }
        do {
            var boundPort: Int?
            for _ in 0..<300 {
                boundPort = await backend.boundPort
                if boundPort != nil { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            guard let port = boundPort else { throw TestFailure.startupTimeout }
            try await body(port, backend)
            await backend.stop()
            try await run.value
        } catch {
            run.cancel()
            await backend.stop()
            _ = try? await run.value
            throw error
        }
    }

    func fetch(port: Int, method: String = "GET", path: String = "/", data: Data? = nil) async throws -> (Data, HTTPURLResponse) {
        let url = try #require(URL(string: "http://127.0.0.1:\(port)\(path)"))
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = data
        request.timeoutInterval = 5
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let (body, response) = try await session.data(for: request)
        return (body, try #require(response as? HTTPURLResponse))
    }

    @Test(arguments: nativeSocketVariants)
    func realGetHeadAndDuplicateStart(_ posix: Bool) async throws {
        var app = HTTPApplication()
        app.get { _ in HTTPResponse(body: HTTPBody(string: "native response")) }
        app.method(method: .HEAD, route: HTTPRequestHandlerRouterClosureWrapper(closure: { _ in
            HTTPResponse(body: HTTPBody(string: "native response"))
        }))
        try await withServer(app: app, posix: posix) { port, backend in
            let (body, response) = try await fetch(port: port)
            #expect(response.statusCode == 200)
            #expect(body == Data("native response".utf8))
            #expect(response.value(forHTTPHeaderField: "Connection") != "close")
            let (headBody, head) = try await fetch(port: port, method: "HEAD")
            #expect(headBody.isEmpty)
            #expect(head.value(forHTTPHeaderField: "Content-Length") == "15")
            await #expect(throws: HTTPServerError.self) { try await backend.start(host: "127.0.0.1", port: 0) }
        }
    }

    @Test(arguments: nativeSocketVariants)
    func largeStreamingEcho(_ posix: Bool) async throws {
        var app = HTTPApplication()
        app.post { request -> HTTPResponse in
            let stream = try #require(request.bodyStream)
            return HTTPResponse(stream: stream)
        }
        let input = Data(repeating: 97, count: 256 * 1024 + 13)
        try await withServer(app: app, posix: posix) { port, _ in
            let (body, response) = try await fetch(port: port, method: "POST", data: input)
            #expect(response.statusCode == 200)
            #expect(body == input)
        }
    }

    @Test(arguments: nativeSocketVariants)
    func boundedCollectionRejectsOversize(_ posix: Bool) async throws {
        var app = HTTPApplication()
        app.post { request -> HTTPResponse in
            let body = try await request.collectBody(upTo: 4)
            return HTTPResponse(body: body)
        }
        try await withServer(app: app, posix: posix) { port, _ in
            let (_, response) = try await fetch(port: port, method: "POST", data: Data(repeating: 97, count: 5))
            #expect(response.statusCode == 413)
        }
    }

    @Test(arguments: nativeSocketVariants)
    func shutdownAndRestart(_ posix: Bool) async throws {
        let backend = NativeHTTPServerBackend(identity: .http, app: HTTPApplication(), limits: .init(),
                                               listenerFactory: { try makeTestListener(posix: posix) })
        var nextPort = 0
        for _ in 0..<3 {
            let desiredPort = nextPort
            let run = Task { try await backend.start(host: "127.0.0.1", port: desiredPort) }
            for _ in 0..<300 {
                if await backend.boundPort != nil { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(await backend.boundPort != nil)
            nextPort = await backend.boundPort ?? 0
            await backend.stop()
            try await run.value
            #expect(await backend.boundPort == nil)
        }
    }

    @Test func nativeTLSFailsExplicitly() async throws {
        let app = HTTPApplication()
        let server = HTTPServer(identity: .secure(.pair(privateKey: .data(Data()), certificate: .data(Data())), mode: .http1), app: app)
        await #expect(throws: HTTPServerError.self) { try await server.start(host: "127.0.0.1", port: 0) }
    }
    #if !os(Windows)
    private func rawClient(port: Int) throws -> POSIXSocketConnection {
        #if os(Linux)
        let fd = socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
        #else
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        #endif
        guard fd >= 0 else { throw NativeTransportError.system(errno) }
        do {
            var address = sockaddr_in()
            address.sin_family = sa_family_t(AF_INET)
            address.sin_port = UInt16(port).bigEndian
            guard inet_pton(AF_INET, "127.0.0.1", &address.sin_addr) == 1 else { throw TestFailure.startupTimeout }
            let result = withUnsafePointer(to: &address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
            guard result == 0, fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else { throw NativeTransportError.system(errno) }
            #if !os(Linux)
            var enabled: Int32 = 1
            guard setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &enabled, socklen_t(MemoryLayout<Int32>.size)) == 0 else {
                throw NativeTransportError.system(errno)
            }
            #endif
            return POSIXSocketConnection(descriptor: fd)
        } catch { _ = close(fd); throw error }
    }

    private func rawResponse(port: Int, wire: String) async throws -> String {
        let client = try rawClient(port: port)
        defer { client.close() }
        try await client.send(Data(wire.replacingOccurrences(of: "Host: a\r\n", with: "Host: a\r\nConnection: close\r\n").utf8))
        var result = Data()
        while true {
            let received = try await client.receive(maximumBytes: 4096)
            result.append(received.bytes)
            guard result.count < 1024 * 1024 else { throw NativeTransportError.invalidReceive }
            if received.isEOF { break }
        }
        return String(decoding: result, as: UTF8.self)
    }

    @Test(arguments: nativeSocketVariants)
    func zeroLengthSpellingKeepsTheNextRequest(_ posix: Bool) async throws {
        var app = HTTPApplication()
        app.get { _ in HTTPResponse(status: .noContent) }
        try await withServer(app: app, posix: posix) { port, _ in
            let client = try rawClient(port: port)
            defer { client.close() }
            let first = "GET / HTTP/1.1\r\nHost: a\r\nContent-Length: 00\r\n\r\n"
            let last = "GET / HTTP/1.1\r\nHost: a\r\nConnection: close\r\n\r\n"
            try await client.send(Data((first + last).utf8))
            var output = Data()
            while true {
                let input = try await client.receive(maximumBytes: 4096)
                output.append(input.bytes)
                if input.isEOF { break }
            }
            let text = String(decoding: output, as: UTF8.self)
            #expect(text.components(separatedBy: "HTTP/1.1 204").count == 3)
        }
    }

    @Test(arguments: nativeSocketVariants)
    func rejectsExcessConnectionsWhileServingAnAdmittedRequest(_ posix: Bool) async throws {
        let gate = ServerLifecycleFoundationTests.BindGate()
        var app = HTTPApplication()
        app.get { _ -> HTTPResponse in
            await gate.wait()
            return HTTPResponse(status: .noContent)
        }
        var limits = HTTPServerLimits()
        limits.maximumConnections = 1
        try await withServer(app: app, posix: posix, limits: limits) { port, _ in
            let first = Task { try await rawResponse(port: port, wire: "GET / HTTP/1.1\r\nHost: a\r\n\r\n") }
            for _ in 0..<200 {
                if await gate.entered { break }
                try await Task.sleep(for: .milliseconds(5))
            }
            #expect(await gate.entered)
            do {
                let extra = try rawClient(port: port)
                defer { extra.close() }
                let result = try await extra.receive(maximumBytes: 1)
                #expect(result.isEOF)
            } catch NativeTransportError.system(let code) where code == ECONNRESET {
                // A listener can reject before the peer has completed the handshake.
            } catch {
                await gate.release()
                throw error
            }
            await gate.release()
            let output = try await first.value
            #expect(output.hasPrefix("HTTP/1.1 204"))
        }
    }

    @Test(arguments: nativeSocketVariants)
    func malformedFramingExpectAndChunkTrailers(_ posix: Bool) async throws {
        var app = HTTPApplication()
        app.post { request -> HTTPResponse in
            let body = try await request.collectBody(upTo: 100)
            let trailers = try await request.receivedTrailers()
            return HTTPResponse(body: HTTPBody(string: String(decoding: body.data, as: UTF8.self) + (trailers.first(name: "Digest") ?? "")))
        }
        try await withServer(app: app, posix: posix) { port, _ in
            let ambiguous = try await rawResponse(port: port, wire: "POST / HTTP/1.1\r\nHost: a\r\nContent-Length: 1\r\nTransfer-Encoding: chunked\r\n\r\n")
            #expect(ambiguous.hasPrefix("HTTP/1.1 400"))
            let expectation = try await rawResponse(port: port, wire: "POST / HTTP/1.1\r\nHost: a\r\nExpect: 100-continue\r\nContent-Length: 10\r\n\r\n")
            #expect(expectation.hasPrefix("HTTP/1.1 417"))
            let valid = try await rawResponse(port: port, wire: "POST / HTTP/1.1\r\nHost: a\r\nTransfer-Encoding: chunked\r\n\r\n3\r\nabc\r\n0\r\nDigest: done\r\n\r\n")
            #expect(valid.hasPrefix("HTTP/1.1 200"))
            #expect(valid.hasSuffix("abcdone"))
            let malformed = try await rawResponse(port: port, wire: "POST / HTTP/1.1\r\nHost: a\r\nTransfer-Encoding: chunked\r\n\r\nZ\r\n")
            #expect(malformed.hasPrefix("HTTP/1.1 400"))
        }
    }

    @Test(arguments: nativeSocketVariants)
    func idleDeadlineAndPendingReadCancellation(_ posix: Bool) async throws {
        var limits = HTTPServerLimits()
        limits.idleTimeoutSeconds = 1
        try await withServer(app: HTTPApplication(), posix: posix, limits: limits) { port, _ in
            let client = try rawClient(port: port)
            defer { client.close() }
            let result = try await client.receive(maximumBytes: 1)
            #expect(result.isEOF)
            let second = try rawClient(port: port)
            let read = Task { try await second.receive(maximumBytes: 1) }
            read.cancel()
            await #expect(throws: (any Error).self) { try await read.value }
            second.close()
        }
    }
    #endif

    @Test(arguments: nativeSocketVariants)
    func gracefulActiveResponseAndResponseTimeout(_ posix: Bool) async throws {
        let gate = ServerLifecycleFoundationTests.BindGate()
        var app = HTTPApplication()
        app.get { _ -> HTTPResponse in
            await gate.wait()
            return HTTPResponse(body: HTTPBody(string: "finished"))
        }
        try await withServer(app: app, posix: posix) { port, backend in
            let response = Task { try await fetch(port: port) }
            for _ in 0..<300 {
                if await gate.entered { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(await gate.entered)
            let stop = Task { await backend.stop() }
            await gate.release()
            let (body, _) = try await response.value
            #expect(body == Data("finished".utf8))
            await stop.value
        }
        #if !os(Windows)
        var slow = HTTPApplication()
        slow.get { _ -> HTTPResponse in
            try await Task.sleep(for: .seconds(60))
            return HTTPResponse()
        }
        var limits = HTTPServerLimits()
        limits.responseTimeoutSeconds = 1
        try await withServer(app: slow, posix: posix, limits: limits) { port, _ in
            let output = try await rawResponse(port: port, wire: "GET / HTTP/1.1\r\nHost: a\r\n\r\n")
            #expect(output.isEmpty)
        }
        #endif

    }

    @Test func admissionIsReleasedWithOwnership() throws {
        let admission = NativeAdmission(limit: 1)
        var permit: NativeConnectionPermit? = admission.acquire()
        #expect(permit != nil)
        #expect(admission.acquire() == nil)
        permit = nil
        #expect(admission.acquire() != nil)
    }

    #if !os(Windows)
    @Test(arguments: nativeSocketVariants)
    func forcedShutdownDoesNotAwaitNoncooperativeRoute(_ posix: Bool) async throws {
        let gate = ServerLifecycleFoundationTests.BindGate()
        var app = HTTPApplication()
        app.get { _ -> HTTPResponse in
            await gate.wait()
            return HTTPResponse()
        }
        var limits = HTTPServerLimits()
        limits.shutdownGracePeriodSeconds = 0
        try await withServer(app: app, posix: posix, limits: limits) { port, backend in
            let client = try rawClient(port: port)
            defer { client.close() }
            try await client.send(Data("GET / HTTP/1.1\r\nHost: a\r\n\r\n".utf8))
            for _ in 0..<300 {
                if await gate.entered { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(await gate.entered)
            await backend.stop()
            #expect(await backend.boundPort == nil)
            // Release only after stop returns, proving shutdown did not wait for this route.
            await gate.release()
            let result = try await client.receive(maximumBytes: 1024)
            #expect(result.isEOF && result.bytes.isEmpty)
        }
    }
    #endif

    @Test(arguments: nativeSocketVariants)
    func cancellingStartStopsListener(_ posix: Bool) async throws {
        let backend = NativeHTTPServerBackend(identity: .http, app: HTTPApplication(), limits: .init(),
                                               listenerFactory: { try makeTestListener(posix: posix) })
        let run = Task { try await backend.start(host: "127.0.0.1", port: 0) }
        for _ in 0..<300 {
            if await backend.boundPort != nil { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(await backend.boundPort != nil)
        run.cancel()
        await #expect(throws: CancellationError.self) { try await run.value }
        #expect(await backend.boundPort == nil)
        await backend.stop()
    }

    #if !os(Windows)
    @Test(arguments: nativeSocketVariants)
    func suppressedResponsesDoNotInventLengths(_ posix: Bool) async throws {
        var app = HTTPApplication()
        app.get { _ in HTTPResponse(status: .notModified) }
        app.method(method: .HEAD, route: HTTPRequestHandlerRouterClosureWrapper(closure: { _ in
            HTTPResponse(stream: try HTTPBodyStream.bytes(HTTPBody(string: "unknown-length representation")))
        }))
        try await withServer(app: app, posix: posix) { port, _ in
            let notModified = try await rawResponse(port: port, wire: "GET / HTTP/1.1\r\nHost: a\r\n\r\n")
            #expect(notModified.hasPrefix("HTTP/1.1 304"))
            #expect(!notModified.lowercased().contains("content-length:"))
            let head = try await rawResponse(port: port, wire: "HEAD / HTTP/1.1\r\nHost: a\r\n\r\n")
            #expect(head.hasPrefix("HTTP/1.1 200"))
            #expect(!head.lowercased().contains("content-length:"))
            #expect(!head.contains("unknown-length representation"))
        }
    }
    #endif


}
