import Testing
@testable import WebPortingKit

@Suite("Explicit HTTP/1 request targets")
struct HTTP1RequestTargetTests {
    @Test func formsRemainDistinct() throws {
        #expect(try HTTP1RequestTarget("/a%20b?x=1", method: .GET) == .origin(pathAndQuery: "/a%20b?x=1"))
        #expect(try HTTP1RequestTarget("https://example.com:443/a", method: .GET) ==
                .absolute(scheme: "https", authority: "example.com:443", pathAndQuery: "/a"))
        #expect(try HTTP1RequestTarget("[::1]:443", method: .CONNECT) == .authority(hostAndPort: "[::1]:443"))
        #expect(try HTTP1RequestTarget("*", method: .OPTIONS) == .asterisk)
    }

    @Test(arguments: ["*", "relative", "/bad%", "/bad%GG", "/a#fragment", "/a\\b", "/ü",
                      "http://user@example.com/", "http://[:::1]/", "http://a:99999/", "ftp://example.com/"])
    func rejectsInvalidTargets(_ target: String) {
        #expect(throws: HTTP1RequestTarget.Failure.invalidTarget) { try HTTP1RequestTarget(target, method: .GET) }
    }

    @Test(arguments: ["localhost", "a:80", "[::1]", "[2001:db8::1]:443", "[::ffff:192.0.2.1]",
                      "[1:2:3:4:5:6:7:8]", "[ffff:ffff:ffff:ffff:ffff:ffff:255.255.255.255]:443"])
    func acceptsAuthorities(_ authority: String) {
        #expect(HTTP1RequestTarget.validAuthority(authority))
    }

    @Test(arguments: ["", "a b", "a,b", "user@host", "a/b", "a:0", "a:", "a:-1", "a:65536", "[::1",
                      "[1::2::3]", "host:80:90", "[1:2:3]", "[1:2:3:4:5:6:7:8::]", "[::ffff:999.0.0.1]", "[::ffff:01.0.0.1]", "[::1]evil"])
    func rejectsAuthorities(_ authority: String) {
        #expect(!HTTP1RequestTarget.validAuthority(authority))
    }
}
