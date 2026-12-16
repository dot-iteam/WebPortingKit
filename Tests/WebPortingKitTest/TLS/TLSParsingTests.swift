import Foundation
import Testing
@testable import WebPortingKit

@Suite("TLS identity parsing boundaries")
struct TLSParsingTests {
    @Test func shortAndLongDERFields() throws {
        let short = try DERFields.sequence(Data([0x30, 6, 2, 1, 0, 4, 1, 42]))
        #expect(short.map(\.tag) == [2, 4])
        #expect(short.map(\.data) == [Data([0]), Data([42])])
        let payload = Data(repeating: 0xaa, count: 128)
        let long = try DERFields.sequence(Data([0x30, 0x81, 131, 4, 0x81, 128]) + payload)
        #expect(long.count == 1)
        #expect(long.first?.data == payload)
        #expect(try DERFields.sequence(Data([0x30, 0])).isEmpty)
    }

    @Test(arguments: [
        [], [0x30], [0x31, 0], [0x30, 0, 0], [0x30, 0x80],
        [0x30, 0x85, 1, 1, 1, 1, 1], [0x30, 0x81], [0x30, 0x81, 0],
        [0x30, 0x81, 1, 0], [0x30, 0x82, 0, 128], [0x30, 2, 4], [0x30, 2, 4, 1]
    ] as [[UInt8]])
    func rejectsMalformedDER(_ bytes: [UInt8]) {
        #expect(throws: HTTPServerError.self) { try DERFields.sequence(Data(bytes)) }
    }

    @Test func everyDERTruncationFails() {
        let data = Data([0x30, 6, 2, 1, 0, 4, 1, 42])
        for count in 0..<data.count {
            #expect(throws: HTTPServerError.self) { try DERFields.sequence(Data(data.prefix(count))) }
        }
    }

    @Test func PEMPreservesChainOrder() throws {
        let text = "-----BEGIN CERTIFICATE-----\nAQI=\n-----END CERTIFICATE-----\n-----BEGIN CERTIFICATE-----\r\nAwQ=\r\n-----END CERTIFICATE-----"
        let blocks = try PEMDocument(Data(text.utf8)).blocks
        #expect(blocks.map(\.label) == ["CERTIFICATE", "CERTIFICATE"])
        #expect(blocks.map(\.data) == [Data([1, 2]), Data([3, 4])])
    }

    @Test(arguments: ["", "garbage", "-----BEGIN CERTIFICATE", "-----BEGIN CERTIFICATE-----AQI=",
                      "-----BEGIN CERTIFICATE-----AQI=-----END PRIVATE KEY-----",
                      "-----BEGIN CERTIFICATE-----!-----END CERTIFICATE-----",
                      "-----BEGIN CERTIFICATE----------END CERTIFICATE-----"])
    func malformedPEM(_ text: String) {
        #expect(throws: HTTPServerError.self) { try PEMDocument(Data(text.utf8)) }
    }

    @Test func invalidUTF8PEMAndRemoteIdentity() throws {
        #expect(throws: HTTPServerError.self) { try PEMDocument(Data([255])) }
        let remote = try #require(URL(string: "https://example.invalid/private.pem"))
        #expect(throws: HTTPServerError.self) { try SecureServerIdentity.url(remote).loadPEM() }
    }
}
