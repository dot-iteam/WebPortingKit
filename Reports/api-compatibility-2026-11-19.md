# Application API compatibility audit — 2026-11-19

**Follow-up:** The user clarified that capability preservation, not old names, is the goal. Only the direct `HTTPCacheValidation` type alias is retained. The cache forwarding functions and `maximumBodySize` initializer described in the historical checkpoint below were subsequently removed; use the current labels and `HTTPServerLimits`. Routing closure additions and their regression tests remain. The alias has no wrapper representation or runtime conversion. The validation counts below describe the earlier checkpoint.

Reference: GitHub `dot-iteam/WebPortingKit`, HEAD `a35be75c7224300023773d46cf5c4546d9ef4b4c`, confirmed with `git ls-remote`. The same commit is available locally, so its source was read without changing the working tree. The on-disk `WebPortingKitBackup` also remains present and was not modified.

## Restored and completed

| API | Current behavior |
| --- | --- |
| `HTTPCacheValidation` | Alias of `HTTPCacheValidators`; original initializer and properties remain usable |
| `HTTPHeaders.add(cacheValidation:cacheControl:)` | Forwards to the owned-header validator implementation |
| `httpCacheHeaders(validation:cacheControl:)` | Original label restored |
| `isNotModified(request:validation:)` | Original label restored, retaining current GET/HEAD and conditional-request correctness rules |
| `HTTPServer(identity:maximumBodySize:app:)` | Maps the explicit size to `HTTPServerLimits.maximumRequestBodyBytes` on the native backend |
| `app.method` / `app.matchMethod` trailing closures | Added all three closure forms, using the existing default-router adapters; these were absent at the application level even in the reference commit |

## Routing syntax verified

The reference and current source both already contain context-mutating, response-returning, and Data-returning trailing-closure overloads for `get`, `post`, `put`, `delete`, `matchGet`, `matchPost`, `matchPut`, and `matchDelete`. No removal of these declarations was found. The original root forms `app.get { request in ... }` and `app.post { request in ... }` also compile.

`LegacyCompatibilityTests`, in the public API target without `@testable`, now exercises 30 exact/prefix method-and-closure combinations plus root GET/POST. It checks dispatch, response bytes, middleware preservation, and body limits. Separate tests check the restored cache labels and native validation of the legacy server size argument. A concrete failing user call has been requested to diagnose any additional inference or call-site issue; no specific failure has yet been supplied.

## Migration boundaries retained

The declaration comparison also found the intentional NIO transport/type replacement. `ByteBuffer` bodies use `HTTPBody`; NIO `HTTPHandler`, `ChannelCapture`, and `RequestCombination` are replaced by private native connection processing and bounded body streams. They are not recreated as misleading aliases to incompatible channel types.

Body buffering behavior is still different from the old NIO server: network requests expose a stream, and callers use `collectBody(upTo:)` or `getForm(_:upTo:)`. The original synchronous form helpers remain for buffered requests. This audit does not silently buffer every request or revert streaming. Likewise, the current default body budget remains unchanged; callers can now specify their former budget through the restored initializer. The user-requested `.negotiated1to2` spelling remains unchanged.

Response builders, redirects, middleware, not-found handlers, static/bundle/embedded resources, form decoders, cookies, ETags, and last-modified helpers retain their high-level APIs using owned HTTP values. Existing protocol and security fixes are retained.

## Validation

- Xcode build including test targets passed.
- macOS full suite: 389 implementation + 10 public API tests passed.
- Linux ARM64 full suite: 391 implementation + 10 public API tests passed.
- Working-tree whitespace check passed.

Detailed logs: `/private/tmp/wpk-compatibility-tests.log`, `/private/tmp/wpk-compatibility-linux.log`.
