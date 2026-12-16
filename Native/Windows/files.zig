const std = @import("std");
const abi = @import("abi.zig");
const win = abi.win;

pub const panic = abi.panic;

const File = anyopaque;
const max_path = 32_767;
const ticks_per_second = 10_000_000;
const windows_epoch_offset = 11_644_473_600;

fn separator(unit: u16) bool {
    return unit == '\\' or unit == '/';
}

fn equalASCII(path: []const u16, lower: []const u8) bool {
    if (path.len != lower.len) return false;
    for (path, lower) |unit, expected| {
        if (unit > 127 or std.ascii.toLower(@intCast(unit)) != expected) return false;
    }
    return true;
}

fn deviceName(component: []const u16) bool {
    const end = std.mem.indexOfScalar(u16, component, '.') orelse component.len;
    const name = std.mem.trimEnd(u16, component[0..end], &.{' '});
    for ([_][]const u8{ "con", "prn", "aux", "nul", "conin$", "conout$" }) |reserved| {
        if (equalASCII(name, reserved)) return true;
    }
    if (name.len != 4 or !(equalASCII(name[0..3], "com") or equalASCII(name[0..3], "lpt"))) return false;
    return switch (name[3]) {
        '1'...'9', 0x00b9, 0x00b2, 0x00b3 => true,
        else => false,
    };
}

fn validFilePath(path: [:0]const u16) bool {
    if (path.len == 0 or path.len >= max_path or separator(path[path.len - 1])) return false;
    // Reject Win32 device namespaces and alternate streams before opening a handle.
    if (path.len >= 4 and separator(path[0]) and separator(path[1]) and
        (path[2] == '.' or path[2] == '?') and separator(path[3])) return false;
    const drive = path.len >= 3 and path[1] == ':' and separator(path[2]) and
        path[0] <= 127 and std.ascii.isAlphabetic(@intCast(path[0]));
    const unc = path.len >= 4 and separator(path[0]) and separator(path[1]) and !separator(path[2]);
    if (!drive and !unc) return false;
    var basename: usize = 0;
    for (path, 0..) |unit, index| {
        if (unit == ':' and !(index == 1 and drive))
            return false;
        if (separator(unit) or unit == ':') basename = index + 1;
    }
    const leaf = path[basename..];
    return leaf.len != 0 and leaf[leaf.len - 1] != ' ' and leaf[leaf.len - 1] != '.' and !deviceName(leaf);
}

fn finalPath(handle: win.HANDLE, storage: *[max_path]u16) ?[]const u16 {
    const flags = win.FILE_NAME_NORMALIZED | win.VOLUME_NAME_DOS;
    const length = win.GetFinalPathNameByHandleW(handle, storage, storage.len, flags);
    if (length == 0 or length >= storage.len) return null;
    return storage[0..length];
}

fn containsPath(root: []const u16, file: []const u16) bool {
    // Case matters for directories configured with NTFS case sensitivity.
    const prefix = std.mem.trimEnd(u16, root, &.{'\\'});
    return prefix.len != 0 and file.len > prefix.len + 1 and file[prefix.len] == '\\' and
        std.mem.startsWith(u16, file, prefix);
}

fn contained(root: win.HANDLE, file: win.HANDLE) bool {
    var root_storage: [max_path]u16 = undefined;
    var file_storage: [max_path]u16 = undefined;
    const root_path = finalPath(root, &root_storage) orelse return false;
    const file_path = finalPath(file, &file_storage) orelse return false;
    return containsPath(root_path, file_path);
}

fn openRoot(path: [*:0]const u16) win.HANDLE {
    const root = win.CreateFileW(path, win.FILE_READ_ATTRIBUTES, win.FILE_SHARE_READ | win.FILE_SHARE_WRITE, null, win.OPEN_EXISTING, win.FILE_FLAG_BACKUP_SEMANTICS, null);
    if (root == win.INVALID_HANDLE_VALUE) return root;
    var info: win.BY_HANDLE_FILE_INFORMATION = undefined;
    if (win.GetFileType(root) != win.FILE_TYPE_DISK or win.GetFileInformationByHandle(root, &info) == 0 or
        info.dwFileAttributes & win.FILE_ATTRIBUTE_DIRECTORY == 0)
    {
        _ = win.CloseHandle(root);
        win.SetLastError(win.ERROR_DIRECTORY);
        return win.INVALID_HANDLE_VALUE;
    }
    return root;
}

export fn wpk_win_file_open(path: ?[*:0]const u16, root: ?[*:0]const u16, modified: *i64, failure: *u32) ?*File {
    modified.* = 0;
    failure.* = win.ERROR_INVALID_NAME;
    const filename = path orelse return null;
    if (!validFilePath(std.mem.span(filename))) return null;

    const directory = if (root) |path_root| openRoot(path_root) else null;
    if (directory == win.INVALID_HANDLE_VALUE) {
        failure.* = win.GetLastError();
        return null;
    }
    defer if (directory) |handle| {
        _ = win.CloseHandle(handle);
    };

    const handle = win.CreateFileW(filename, win.GENERIC_READ, win.FILE_SHARE_READ | win.FILE_SHARE_WRITE | win.FILE_SHARE_DELETE, null, win.OPEN_EXISTING, win.FILE_FLAG_OPEN_REPARSE_POINT |
        win.FILE_FLAG_BACKUP_SEMANTICS | win.FILE_FLAG_SEQUENTIAL_SCAN, null);
    if (handle == win.INVALID_HANDLE_VALUE) {
        failure.* = win.GetLastError();
        return null;
    }
    var keep_handle = false;
    defer if (!keep_handle) {
        _ = win.CloseHandle(handle);
    };

    var info: win.BY_HANDLE_FILE_INFORMATION = undefined;
    if (win.GetFileType(handle) != win.FILE_TYPE_DISK or win.GetFileInformationByHandle(handle, &info) == 0 or
        info.dwFileAttributes & (win.FILE_ATTRIBUTE_DIRECTORY | win.FILE_ATTRIBUTE_REPARSE_POINT) != 0 or
        (directory != null and !contained(directory, handle)))
    {
        failure.* = win.ERROR_FILE_NOT_FOUND;
        return null;
    }
    const ticks = (@as(u64, info.ftLastWriteTime.dwHighDateTime) << 32) | info.ftLastWriteTime.dwLowDateTime;
    modified.* = @as(i64, @intCast(ticks / ticks_per_second)) - windows_epoch_offset;
    failure.* = 0;

    keep_handle = true;
    return handle;
}

export fn wpk_win_file_read(file: *const File, bytes: ?[*]u8, size: u32, count: *u32) u32 {
    count.* = 0;
    if (size == 0) return 0;
    const destination = bytes orelse return win.ERROR_INVALID_PARAMETER;
    var read: win.DWORD = 0;
    if (win.ReadFile(@constCast(file), destination, size, &read, null) == 0) return win.GetLastError();
    count.* = read;
    return 0;
}

export fn wpk_win_file_close(file: *File) void {
    _ = win.CloseHandle(file);
}

test "paths reject alternate streams and DOS devices" {
    try std.testing.expect(validFilePath(abi.wide("C:\\public\\index.html")));
    try std.testing.expect(!validFilePath(abi.wide("C:\\public\\index.html:secret")));
    try std.testing.expect(!validFilePath(abi.wide("C:\\public\\COM¹.txt")));
    try std.testing.expect(!validFilePath(abi.wide("\\\\.\\pipe\\public")));
    try std.testing.expect(!validFilePath(abi.wide("C:\\public\\page.")));
}

test "containment requires a canonical component boundary" {
    const root = abi.wide("C:\\public");
    try std.testing.expect(containsPath(root, abi.wide("C:\\public\\file")));
    try std.testing.expect(!containsPath(root, abi.wide("C:\\publicity\\file")));
    try std.testing.expect(!containsPath(root, abi.wide("C:\\Public\\file")));
    try std.testing.expect(containsPath(abi.wide("C:\\"), abi.wide("C:\\file")));
    try std.testing.expect(!containsPath(abi.wide("C:\\"), abi.wide("C:\\")));
}
