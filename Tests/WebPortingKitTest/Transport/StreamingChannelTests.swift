import Foundation
import Testing
@testable import WebPortingKit

@Suite("Streaming channel contracts")
struct StreamingChannelTests {
    @Test func pipelinedResponsesStayOrdered() async throws {
        var app = HTTPApplication()
        app.get("one") { _ in
            try await Task.sleep(for: .milliseconds(5))
            return HTTPResponse(body: HTTPBody(string: "FIRST"))
        }
        app.get("two") { _ in HTTPResponse(body: HTTPBody(string: "SECOND")) }
        let output = await wireResponse("GET /one HTTP/1.1\r\nHost: localhost\r\n\r\nGET /two HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n", app: app)
        #expect(output.components(separatedBy: "200 OK").count == 3)
        if let first = output.range(of: "FIRST"), let second = output.range(of: "SECOND") {
            #expect(first.lowerBound < second.lowerBound)
        } else { Issue.record("Both pipelined responses must arrive") }
    }

    @Test func trailersAreAvailableAfterStreamEOF() async throws {
        var app = HTTPApplication()
        app.post { request in
            let body = try await request.collectBody(upTo: 10)
            let trailers = try await request.receivedTrailers()
            return HTTPResponse(headers: trailers, body: body)
        }
        let response = await wireResponse(requestWire(method: "POST", headers: "Transfer-Encoding: chunked\r\n", body: "5\r\nbytes\r\n0\r\nx-trailer: ok\r\n\r\n"), app: app)
        #expect(response.lowercased().contains("x-trailer: ok"))
        #expect(response.hasSuffix("bytes"))
    }

    @Test func headerBudgetRejectsBeforeRoute() async throws {
        let recorder = BodyRecorder()
        var app = HTTPApplication()
        app.get { _ in await recorder.record("called"); return HTTPResponse() }
        var limits = HTTPServerLimits()
        limits.maximumHeaderBytes = 10
        let response = await wireResponse(requestWire(headers: "x: 123456789\r\n"), app: app, limits: limits)
        #expect(response.hasPrefix("HTTP/1.1 431"))
        #expect(await recorder.calls() == 0)
    }

    @Test func idleDeadlineClosesConnection() async throws {
        var limits = HTTPServerLimits()
        limits.idleTimeoutSeconds = 1
        let connection = NativeWireConnection()
        await NativeHTTPConnection.serve(connection, exchange: HTTPExchange(app: HTTPApplication(), maximumBodySize: 100), limits: limits)
        #expect(connection.isClosed)
        #expect(connection.text.isEmpty)
    }
}

extension StreamingChannelTests {
    @Test func responseDeadlineCancelsRoute() async throws {
        actor Observation {
            var entered = false
            var cancelled = false
            func markEntered() { entered = true }
            func markCancelled() { cancelled = true }
        }
        let observation = Observation()
        var app = HTTPApplication()
        app.get { _ -> HTTPResponse in
            await observation.markEntered()
            do { try await Task.sleep(for: .seconds(60)) }
            catch { await observation.markCancelled(); throw error }
            return HTTPResponse()
        }
        var limits = HTTPServerLimits()
        limits.responseTimeoutSeconds = 1
        let response = await wireResponse(requestWire(), app: app, limits: limits)
        #expect(await observation.entered)
        #expect(await observation.cancelled)
        #expect(response.isEmpty)
    }
}
