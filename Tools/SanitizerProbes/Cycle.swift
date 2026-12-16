final class Cycle {
    var callback: (() -> Void)?
    func use() {}
    init() { callback = { self.use() } }
}
@inline(never) func leak() { _ = Cycle() }
leak()
