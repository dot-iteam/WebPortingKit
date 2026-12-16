#if !hasFeature(Embedded)
import Foundation

/// Converts a validated wire target without interpreting an origin path as an authority.
func httpRequestURL(_ target: String) -> URL? {
    // A generic URI parser treats //segment as an authority. An explicit empty
    // authority preserves every path segment and the original percent escapes.
    URL(string: target.hasPrefix("//") ? "//" + target : target)
}
#endif
