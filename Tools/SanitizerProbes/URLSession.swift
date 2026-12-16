import Foundation
import FoundationNetworking
@main struct Probe {
    static func main() async throws {
        guard let url = URL(string: "http://127.0.0.1:1/") else { return }
        let session = URLSession(configuration: .ephemeral)
        for _ in 0..<10 {
            _ = try? await session.data(from: url)
        }
        session.invalidateAndCancel()
        try await Task.sleep(for: .seconds(1))
    }
}
