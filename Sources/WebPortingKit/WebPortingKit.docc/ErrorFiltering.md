# Error Filtering

Embedded Swift always returns the configured fallback. The disclosure predicates and error type rules below apply to standard Swift.

Configure the application before constructing ``HTTPServer``:

```swift
app.errorFilter = HTTPErrorFilter(
    fallbackMessage: "Something went wrong. Please try again.",
    allowsDetails: { $0 is MyPublicError },
    blocksDetails: { $0 is DatabaseError || $0 is CredentialError }
)
```

Type checks include subclasses. Predicates can also match individual enum cases.
An explicit allow predicate replaces the defaults in both build configurations.

Without an allow predicate, debug builds show unblocked descriptions; release
builds expose only errors conforming to HTTPPublicError:

```swift
struct InvalidInput: HTTPPublicError {
    let publicMessage = "Please check the submitted fields."
}
```

Adopt HTTPSensitiveError on an error type or base error class to always hide its
details. Sensitive markers and block predicates override all allow rules,
including HTTPPublicError conformance.

Filtering examines the thrown error, not underlying or wrapped errors. Classify
wrappers explicitly. Predicates run on the event loop and must not block.

Thrown route and middleware errors return plain-text UTF-8 500 responses with
no-store caching. Hidden or empty messages use a nonempty fallback. HEAD retains
the representation length without sending a body. Explicit route responses are
unaffected.


See <doc:MigrationAndChanges> for other compatibility changes.
