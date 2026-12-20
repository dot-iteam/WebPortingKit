// Root for a static Windows archive. Referencing these modules includes their C exports.
pub const panic = @import("abi.zig").panic;

comptime {
    _ = @import("sockets.zig");
    _ = @import("tls.zig");
    _ = @import("files.zig");
}
