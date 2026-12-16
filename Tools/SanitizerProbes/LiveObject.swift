final class Object {}
final class Holder { weak var value: Object? }
let object = Object()
@inline(never) func exercise() {
    let holder = Holder()
    holder.value = object
    precondition(holder.value != nil)
}
exercise()
withExtendedLifetime(object) {}
