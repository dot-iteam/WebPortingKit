import Foundation
import Testing
@testable import WebPortingKit

/// Reproducible mutation corpus; not a substitute for a coverage-guided fuzzer.
@Suite("Seeded parser mutation stress", .timeLimit(.minutes(1)))
struct SeededParserTests {
    struct Generator {
        var state: UInt64 = 0x57504b
        mutating func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state
        }
    }
    @Test func malformedInputsStayBounded() throws {
        var random = Generator()
        let seed = Array("POST / HTTP/1.1\r\nHost: a\r\nTransfer-Encoding: chunked\r\n\r\n3\r\nabc\r\n0\r\n\r\n".utf8)
        for _ in 0..<3000 {
            var bytes = seed
            for _ in 0..<4 { bytes[Int(random.next() % UInt64(bytes.count))] = UInt8(truncatingIfNeeded: random.next()) }
            var decoder = try HTTP1RequestDecoder()
            var cursor = 0
            var events = 0
            do {
                while let _ = try decoder.next(in: Data(bytes), cursor: &cursor) {
                    events += 1
                    try #require(events <= bytes.count + 2)
                    #expect(cursor <= bytes.count)
                }
                try decoder.finish()
            } catch is HTTP1RequestDecoder.Failure {} // Expected rejection of mutated wire data.
            var hpack = HPACKDecoder(maximumHeaderBytes: 256, maximumHeaderCount: 8)
            let count = Int(random.next() % 64)
            let encoded = Data((0..<count).map { _ in UInt8(truncatingIfNeeded: random.next() >> 32) })
            do { #expect(try hpack.decode(encoded).count <= 8) } catch is HPACKError {}
            do { _ = try DERFields.sequence(encoded) } catch is HTTPServerError {}
        }
    }
}
