import Foundation
import WebPortingKit

@main
struct LinuxSmoke {
    static func main() async throws {
        let arguments = CommandLine.arguments
        guard arguments.count >= 2, let port = Int(arguments[1]) else { return }
        var app = HTTPApplication()
        app.get("ping") { _ in HTTPResponse(body: HTTPBody(string: "wpk-linux-ok")) }
        let identity: HTTPServerIdentity
        if arguments.count == 4 {
            identity = .secure(.pair(privateKey: .file(arguments[2]), certificate: .file(arguments[3])), mode: .negotiated1to2)
        } else { identity = .http }
        let server = HTTPServer(identity: identity, app: app)
        try await server.start(host: "127.0.0.1", port: port)
    }
}
