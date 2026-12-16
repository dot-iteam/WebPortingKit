#if !hasFeature(Embedded)
import Foundation

/// Decodes PEM armor without interpreting the cryptographic material.
struct PEMDocument {
    struct Block {
        let label: String
        let data: Data
    }
    let blocks: [Block]

    init(_ data: Data) throws {
        guard let text = String(data: data, encoding: .utf8) else { throw HTTPServerError.invalidConfiguration }
        var remaining = text[...]
        var blocks: [Block] = []
        while let begin = remaining.range(of: "-----BEGIN ") {
            remaining = remaining[begin.upperBound...]
            guard let labelEnd = remaining.range(of: "-----") else { throw HTTPServerError.invalidConfiguration }
            let label = String(remaining[..<labelEnd.lowerBound])
            remaining = remaining[labelEnd.upperBound...]
            guard let end = remaining.range(of: "-----END \(label)-----") else { throw HTTPServerError.invalidConfiguration }
            let encoded = remaining[..<end.lowerBound].filter { !$0.isWhitespace }
            guard let decoded = Data(base64Encoded: String(encoded)), !decoded.isEmpty else {
                throw HTTPServerError.invalidConfiguration
            }
            blocks.append(Block(label: label, data: decoded))
            remaining = remaining[end.upperBound...]
        }
        guard !blocks.isEmpty else { throw HTTPServerError.invalidConfiguration }
        self.blocks = blocks
    }
}
#endif
