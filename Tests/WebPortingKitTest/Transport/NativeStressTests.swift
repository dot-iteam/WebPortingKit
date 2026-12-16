import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import WebPortingKit

@Suite("Native transport stress", .timeLimit(.minutes(2)))
struct NativeStressTests {
    @Test(arguments: nativeSocketVariants)
    func concurrentStreamingClients(_ posix: Bool) async throws {
        actor Counts {
            var completed = 0
            func finish() { completed += 1 }
        }
        let counts = Counts()
        var app = HTTPApplication()
        app.post { request -> HTTPResponse in
            let body = try await request.collectBody(upTo: 128 * 1024)
            await counts.finish()
            return HTTPResponse(body: body)
        }
        try await NativeServerTests().withServer(app: app, posix: posix) { port, _ in
            try await withThrowingTaskGroup(of: Void.self) { group in
                for client in 0..<16 {
                    group.addTask {
                        let session = URLSession(configuration: .ephemeral)
                        defer { session.invalidateAndCancel() }
                        let url = try #require(URL(string: "http://127.0.0.1:\(port)/"))
                        for iteration in 0..<20 {
                            let payload = Data(repeating: UInt8(client), count: 65536 + iteration)
                            var request = URLRequest(url: url)
                            request.httpMethod = "POST"
                            request.httpBody = payload
                            request.timeoutInterval = 10
                            let (body, response) = try await session.data(for: request)
                            #expect((response as? HTTPURLResponse)?.statusCode == 200)
                            #expect(body == payload)
                        }
                    }
                }
                try await group.waitForAll()
            }
        }
        #expect(await counts.completed == 320)
    }

    @Test func admissionRemainsBoundedUnderContention() async {
        let admission = NativeAdmission(limit: 8)
        actor Observation {
            var active = 0
            var peak = 0
            var admitted = 0
            func enter() { active += 1; peak = max(peak, active); admitted += 1 }
            func leave() { active -= 1 }
        }
        let observation = Observation()
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<64 {
                group.addTask {
                    for _ in 0..<50 {
                        if let permit = admission.acquire() {
                            await observation.enter()
                            await Task.yield()
                            await observation.leave()
                            withExtendedLifetime(permit) {}
                        } else { await Task.yield() }
                    }
                }
            }
        }
        #expect(await observation.admitted > 0)
        #expect(await observation.peak <= 8)
        #expect(await observation.active == 0)
        let permits = (0..<8).compactMap { _ in admission.acquire() }
        #expect(permits.count == 8)
        #expect(admission.acquire() == nil)
        withExtendedLifetime(permits) {}
    }
}
