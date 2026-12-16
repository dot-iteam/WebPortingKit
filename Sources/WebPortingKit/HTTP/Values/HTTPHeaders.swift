/// Ordered fields preserving duplicate values and original spelling.
/// Lookups compare ASCII case-insensitively without allocating lowercase strings.
public struct HTTPHeaders: Sendable, RandomAccessCollection, ExpressibleByDictionaryLiteral {
    public typealias Element = (name: String, value: String)
    public typealias Index = Int
    private var fields: [Element]
    public init(_ fields: [(String, String)] = []) {
        #if hasFeature(Embedded)
        self.fields = fields.map { (name: $0.0, value: $0.1) }
        #else
        self.fields = fields
        #endif
    }
    public init(dictionaryLiteral elements: (String, String)...) { self.init(elements) }
    public var startIndex: Int { fields.startIndex }
    public var endIndex: Int { fields.endIndex }
    public subscript(position: Int) -> Element { fields[position] }
    public subscript(name: String) -> [String] {
        fields.compactMap { Self.sameName($0.name, name) ? $0.value : nil }
    }
    public func first(name: String) -> String? {
        fields.first { Self.sameName($0.name, name) }?.value
    }
    public func contains(name: String) -> Bool { first(name: name) != nil }
    public mutating func add(name: String, value: String) { fields.append((name, value)) }
    public mutating func add(contentsOf other: HTTPHeaders) { fields.append(contentsOf: other.fields) }
    public mutating func remove(name: String) { fields.removeAll { Self.sameName($0.name, name) } }
    public mutating func replaceOrAdd(name: String, value: String) {
        remove(name: name)
        add(name: name, value: value)
    }
    private static func sameName(_ lhs: String, _ rhs: String) -> Bool {
        func fold(_ byte: UInt8) -> UInt8 { (65...90).contains(byte) ? byte + 32 : byte }
        return lhs.utf8.elementsEqual(rhs.utf8) { fold($0) == fold($1) }
    }
}
