import WebPortingKit

@main
struct Smoke {
    static func main() async throws {
        let listener = try TCPListener(host: "127.0.0.1", port: 18801)
        defer { listener.close() }
        let connection = try await listener.accept()
        try await HTTP1Connection.serve(connection) { request in
            guard request.head.method == .GET, request.head.uri == "/ping" else {
                return HTTPResponse(status: .notFound)
            }
            return HTTPResponse(body: HTTPBody(string: "wpk-windows-ok"))
        }
    }
}
