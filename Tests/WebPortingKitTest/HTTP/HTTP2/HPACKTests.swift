import Foundation
import Testing
@testable import WebPortingKit

@Suite("Owned HPACK codec")
struct HPACKTests {
    @Test func rfc7541HuffmanRequestsWithDynamicTable() throws {
        var decoder = HPACKDecoder(maximumHeaderBytes: 16384, maximumHeaderCount: 100)
        let first = try decoder.decode(hex("828684418cf1e3c2e5f23a6ba0ab90f4ff"))
        #expect(first.first(name: ":authority") == "www.example.com")
        #expect(first.first(name: ":path") == "/")
        let second = try decoder.decode(hex("828684be5886a8eb10649cbf"))
        #expect(second.first(name: "cache-control") == "no-cache")
        #expect(second.first(name: ":authority") == "www.example.com")
        let third = try decoder.decode(hex("828785bf408825a849e95ba97d7f8925a849e95bb8e8b4bf"))
        #expect(third.first(name: ":path") == "/index.html")
        #expect(third.first(name: "custom-key") == "custom-value")
    }
    @Test func literalsPreserveDuplicates() throws {
        let original: HTTPHeaders = [":status": "200", "set-cookie": "a=1", "set-cookie": "b=2", "x-test": "hello"]
        var decoder = HPACKDecoder(maximumHeaderBytes: 16384, maximumHeaderCount: 100)
        let decoded = try decoder.decode(HPACKEncoder.encode(original))
        #expect(decoded["set-cookie"] == ["a=1", "b=2"])
    }
    @Test func rejectsInvalidIndexHuffmanAndLimits() {
        for bytes: [UInt8] in [[0x80], [0xff], [0x00, 0x81, 0xff, 0], [0x3f, 0xff, 0xff, 0x7f]] {
            #expect(throws: HPACKError.self) {
                var decoder = HPACKDecoder(maximumHeaderBytes: 1024, maximumHeaderCount: 10)
                _ = try decoder.decode(Data(bytes))
            }
        }
        #expect(throws: HPACKError.self) {
            var decoder = HPACKDecoder(maximumHeaderBytes: 10, maximumHeaderCount: 1)
            _ = try decoder.decode(Data([0x82]))
        }
    }
    private func hex(_ text: String) -> Data {
        var result = Data()
        var index = text.startIndex
        while index < text.endIndex {
            let end = text.index(index, offsetBy: 2)
            if let byte = UInt8(text[index..<end], radix: 16) { result.append(byte) }
            index = end
        }
        return result
    }
}
