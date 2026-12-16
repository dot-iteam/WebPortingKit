#if !hasFeature(Embedded)
import Foundation
#endif

extension HTTPHeaders {
    /// Adds a `Location` header.
    public mutating func add(location: String) {
        self.add(name: "location", value: location)
    }

    #if !hasFeature(Embedded)
    /// Adds a `Location` header from `URL.absoluteString`.
    public mutating func add(location: URL) {
        self.add(location: location.absoluteString)
    }
    #endif
}
