// Independent libcurl leak control. The linker supplies AddressSanitizer so
// allocations performed by the system libcurl are tracked.
const CURL = opaque {};

extern fn curl_global_init(flags: c_long) callconv(.c) c_int;
extern fn curl_global_cleanup() callconv(.c) void;
extern fn curl_easy_init() callconv(.c) ?*CURL;
extern fn curl_easy_setopt(handle: *CURL, option: c_int, ...) callconv(.c) c_int;
extern fn curl_easy_perform(handle: *CURL) callconv(.c) c_int;
extern fn curl_easy_cleanup(handle: *CURL) callconv(.c) void;

const curl_global_default: c_long = 3;
const curlopt_url: c_int = 10002;

export fn main() c_int {
    if (curl_global_init(curl_global_default) != 0) return 1;
    defer curl_global_cleanup();
    for (0..10) |_| {
        const handle = curl_easy_init() orelse return 1;
        defer curl_easy_cleanup(handle);
        const url: [*:0]const u8 = "http://127.0.0.1:1/";
        if (curl_easy_setopt(handle, curlopt_url, url) != 0) return 1;
        // The loopback endpoint is intentionally closed. Cleanup must still
        // release libcurl's resources after a connection failure.
        _ = curl_easy_perform(handle);
    }
    return 0;
}
