#if !hasFeature(Embedded)
import Foundation

extension SecureServerIdentity {
    func loadPEM() throws -> Data {
        switch self {
        case .data(let data): return data
        case .file(let path): return try Data(contentsOf: URL(fileURLWithPath: path))
        case .url(let url):
            guard url.isFileURL else { throw HTTPServerError.invalidConfiguration }
            return try Data(contentsOf: url)
        }
    }
}
#endif
