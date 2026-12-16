final class Object {}
final class Holder { weak var value: Object? }
@inline(never) func exercise() {
    let holder = Holder()
    do {
        let object = Object()
        holder.value = object
        precondition(holder.value != nil)
    }
    precondition(holder.value == nil)
}
for _ in 0..<1000 { exercise() }
