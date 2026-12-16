#if !hasFeature(Embedded)
/// Tracks emitted payload bytes independently of frame and producer chunk sizes.
struct HTTPResponseBodyBudget {
    private(set) var remaining: Int

    mutating func consume(_ count: Int) throws {
        guard count >= 0, count <= remaining else { throw HTTPResponseBodyLimitExceeded() }
        remaining -= count
    }
}

struct HTTPResponseBodyLimitExceeded: Error {}
#endif
