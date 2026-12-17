import _Concurrency

/// A named, typed request-context key. Use distinct names for values of the
/// same type that serve different purposes.
public struct RequestContextKey<Value: Sendable>: Sendable {
    public let name: String

    public init(_ name: String) { self.name = name }
}

/// Per-request storage for middleware, routes, and dependency-style values.
///
/// `RequestContext` is attached to each ``HTTPRequest``. It is an actor so values
/// can be shared safely between asynchronous middleware and route handlers. Values can be keyed by a
/// concrete type, a named key, or a key path in standard Swift.
public actor RequestContext {
    #if !hasFeature(Embedded)
    private var keyPaths: [AnyHashable: any Sendable] = [:]
    #endif
    private var store: [Slot: any Sendable] = [:]

    private enum Slot: Hashable {
        case type(ObjectIdentifier)
        case name(ObjectIdentifier, String)
    }

    private final class Box<Value: Sendable>: Sendable {
        let value: Value
        init(_ value: Value) { self.value = value }
    }

    /// Creates an empty request context.
    public init() {}

    #if !hasFeature(Embedded)
    /// Stores `value` under a key-path identity.
    ///
    /// Use this form when multiple values may have the same Swift type but distinct
    /// semantic meanings.
    ///
    /// - Parameters:
    ///   - value: The value to store.
    ///   - keyPath: The key-path identity used as the storage key.
    public func set<Root, Value: Sendable>(_ value: Value, for keyPath: KeyPath<Root, Value>) {
        keyPaths[keyPath] = value
    }

    /// Returns the value stored for `keyPath`, if present and of the expected type.
    ///
    /// - Parameter keyPath: The key-path identity used as the storage key.
    public func get<Root, Value: Sendable>(_ keyPath: KeyPath<Root, Value>) -> Value? {
        keyPaths[keyPath] as? Value
    }

    /// Removes the value stored for `keyPath`.
    ///
    /// - Parameter keyPath: The key-path identity used as the storage key.
    public func remove<Root, Value: Sendable>(_ keyPath: KeyPath<Root, Value>) {
        keyPaths[keyPath] = nil
    }

    #endif

    /// Stores `value` under its concrete Swift type.
    ///
    /// - Parameters:
    ///   - value: The value to store.
    ///   - type: The type identity used as the storage key. Defaults to `Value.self`.
    public final func set<Value: Sendable>(_ value: Value, as type: Value.Type = Value.self) {
        store[.type(ObjectIdentifier(type))] = Box(value)
    }

    /// Returns the value stored under this concrete type.
    public final func get<Value: Sendable>(_ type: Value.Type) -> Value? {
        (store[.type(ObjectIdentifier(type))] as? Box<Value>)?.value
    }

    /// Removes the value stored under this concrete type.
    public final func remove<Value: Sendable>(_ type: Value.Type) {
        store[.type(ObjectIdentifier(type))] = nil
    }

    /// Stores a value under an application-owned key.
    public final func set<Value: Sendable>(_ value: Value, for key: RequestContextKey<Value>) {
        store[.name(ObjectIdentifier(Value.self), key.name)] = Box(value)
    }

    /// Returns the value stored under an application-owned key.
    public final func get<Value: Sendable>(_ key: RequestContextKey<Value>) -> Value? {
        (store[.name(ObjectIdentifier(Value.self), key.name)] as? Box<Value>)?.value
    }

    /// Removes the value stored under an application-owned key.
    public final func remove<Value: Sendable>(_ key: RequestContextKey<Value>) {
        store[.name(ObjectIdentifier(Value.self), key.name)] = nil
    }
}
