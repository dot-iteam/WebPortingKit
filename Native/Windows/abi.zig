const std = @import("std");

// An invariant failure stops execution without pulling Zig's console,
// stack-symbolication, or page-allocation runtime into a Swift executable.
pub const panic = std.debug.FullPanic(failFast);

fn failFast(_: []const u8, _: ?usize) noreturn {
    @trap();
}

pub const win = @import("win32.zig");

pub fn hresult(code: u32) i32 {
    return @bitCast(if (code == 0 or code & 0x80000000 != 0) code else (code & 0xffff) | 0x80070000);
}

pub fn lastSocketError() u32 {
    return @bitCast(win.WSAGetLastError());
}

pub fn wide(comptime literal: []const u8) [:0]const u16 {
    return std.unicode.utf8ToUtf16LeStringLiteral(literal);
}
