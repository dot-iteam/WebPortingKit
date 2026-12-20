// Compiled by validate-native-abi.py with the hand-written declarations and
// a temporary translation of the matching platform headers.
const actual = @import("actual.zig");
const reference = @import("reference.zig");

fn same(comptime A: type, comptime B: type, comptime name: []const u8, comptime depth: usize) void {
    if (A == B) return;
    const a = @typeInfo(A);
    const b = @typeInfo(B);
    if (@as(@import("std").meta.Tag(@TypeOf(a)), a) != @as(@import("std").meta.Tag(@TypeOf(b)), b))
        @compileError("Type kind differs: " ++ name);
    if (depth == 0) return;
    switch (a) {
        .@"opaque" => {},
        .@"fn" => |f| {
            const g = b.@"fn";
            if (f.param_types.len != g.param_types.len or f.attrs.varargs != g.attrs.varargs)
                @compileError("Function signature differs: " ++ name);
            // The SDK's C calling convention is the Windows ABI on 64-bit targets.
            if (!@import("std").meta.eql(f.attrs.@"callconv", g.attrs.@"callconv"))
                @compileError("Calling convention differs: " ++ name);
            same(f.return_type.?, g.return_type.?, name, depth - 1);
            for (f.param_types, g.param_types) |x, y| same(x.?, y.?, name, depth - 1);
        },
        .pointer => |p| {
            const q = b.pointer;
            if (p.size != q.size or !@import("std").meta.eql(p.attrs, q.attrs) or @sizeOf(A) != @sizeOf(B))
                @compileError("Pointer differs: " ++ name);
            same(p.child, q.child, name, depth - 1);
        },
        .optional => |p| same(p.child, b.optional.child, name, depth - 1),
        .array => |p| {
            if (p.len != b.array.len) @compileError("Array length differs: " ++ name);
            same(p.child, b.array.child, name, depth - 1);
        },
        .@"struct" => |s| {
            if (@sizeOf(A) != @sizeOf(B) or @alignOf(A) != @alignOf(B) or
                s.field_names.len != b.@"struct".field_names.len)
                @compileError("Struct layout differs: " ++ name);
            for (s.field_names, s.field_types) |field, field_type| {
                if (@offsetOf(A, field) != @offsetOf(B, field))
                    @compileError("Field offset differs: " ++ name ++ "." ++ field);
                same(field_type, @FieldType(B, field), name, depth - 1);
            }
        },
        .@"union" => |s| {
            if (@sizeOf(A) != @sizeOf(B) or @alignOf(A) != @alignOf(B) or
                s.field_names.len != b.@"union".field_names.len)
                @compileError("Union layout differs: " ++ name);
            for (s.field_names, s.field_types) |field, field_type| same(field_type, @FieldType(B, field), name, depth - 1);
        },
        .int => |i| {
            if (i.bits != b.int.bits or i.signedness != b.int.signedness)
                @compileError("Integer differs: " ++ name);
        },
        else => @compileError("Unexpected ABI type: " ++ name),
    }
}

comptime {
    @setEvalBranchQuota(1000000);
    for (@typeInfo(actual).@"struct".decl_names) |name| {
        // Function-like C macros are implemented as typed Zig helpers.
        if (@import("std").mem.eql(u8, name, "BIO_set_mem_eof_return") or
            @import("std").mem.eql(u8, name, "SSL_CTX_set_min_proto_version")) continue;
        const a = @field(actual, name);
        const b = if (@import("std").mem.eql(u8, name, "SIO_GET_EXTENSION_FUNCTION_POINTER"))
            @field(reference, "WPK_SIO")
        else
            @field(reference, name);
        if (@TypeOf(a) == type) {
            same(a, b, name, 6);
        } else switch (@typeInfo(@TypeOf(a))) {
            .@"fn" => same(@TypeOf(a), @TypeOf(b), name, 6),
            .int, .comptime_int => {
                if (@as(i128, a) != @as(i128, b))
                    @compileError("Constant differs: " ++ name);
            },
            .optional => {
                if (@intFromPtr(a) != @intFromPtr(b)) @compileError("Pointer constant differs: " ++ name);
            },
            else => @compileError("Unexpected declaration: " ++ name),
        }
    }
}
