#if !hasFeature(Embedded)
import Foundation

enum HPACKHuffman {
    private struct Node: Sendable {
        var zero = -1
        var one = -1
        var symbol: Int?
    }
    private static let tree: [Node] = {
        var nodes = [Node()]
        for (symbol, entry) in HPACKTables.huffman.enumerated() {
            var node = 0
            for shift in stride(from: entry.1 - 1, through: 0, by: -1) {
                let one = (entry.0 >> shift) & 1 != 0
                var next = one ? nodes[node].one : nodes[node].zero
                if next == -1 {
                    next = nodes.count
                    nodes.append(Node())
                    if one { nodes[node].one = next } else { nodes[node].zero = next }
                }
                node = next
            }
            nodes[node].symbol = symbol
        }
        return nodes
    }()

    static func decode(_ bytes: ArraySlice<UInt8>, limit: Int) throws -> [UInt8] {
        var output: [UInt8] = []
        var node = 0
        var suffix = 0
        var suffixIsOnes = true
        for byte in bytes {
            for shift in stride(from: 7, through: 0, by: -1) {
                let one = byte & (1 << shift) != 0
                node = one ? tree[node].one : tree[node].zero
                guard node >= 0 else { throw HPACKError.invalidEncoding }
                suffix += 1
                suffixIsOnes = suffixIsOnes && one
                if let symbol = tree[node].symbol {
                    guard symbol < 256, output.count < limit else { throw HPACKError.invalidEncoding }
                    output.append(UInt8(symbol))
                    node = 0
                    suffix = 0
                    suffixIsOnes = true
                }
            }
        }
        guard node == 0 || (suffix <= 7 && suffixIsOnes) else { throw HPACKError.invalidEncoding }
        return output
    }
}
#endif
