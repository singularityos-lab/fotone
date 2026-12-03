const std = @import("std");
const c = @import("../c.zig").c;

extern fn fotone_extension_id([*:0]const u8) [*:0]u8;
extern fn fotone_extension_path_safe([*]const u8, usize) bool;
extern fn fotone_extension_pattern(*c.GPtrArray, *const StorageString) void;

fn safe(relative: []const u8) bool {
    return fotone_extension_path_safe(relative.ptr, relative.len);
}

const Storage = opaque {};
const StorageString = extern struct {
    data: [*]const u8,
    length: usize,
    owned: u8 = 0,
};

extern fn fotone_extension_storage_open([*:0]const u8) *Storage;
extern fn fotone_extension_storage_close(*Storage) void;
extern fn fotone_extension_request(*Storage, *const StorageString, *c_int) ?*c.GString;

fn extensionRequest(store: *Storage, source: []const u8, messaging: *c_int) ?*c.GString {
    return fotone_extension_request(store, &.{ .data = source.ptr, .length = source.len }, messaging);
}

test "extension ids are stable and use the a to p alphabet" {
    const path = "/usr/share/fotone/extensions/hello";
    const a = fotone_extension_id(path);
    defer c.g_free(a);
    const b = fotone_extension_id(path);
    defer c.g_free(b);
    const other = fotone_extension_id("/other");
    defer c.g_free(other);
    var digest: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(path, &digest, .{});
    var expected: [32]u8 = undefined;
    for (digest[0..16], 0..) |byte, index| {
        expected[index * 2] = 'a' + (byte >> 4);
        expected[index * 2 + 1] = 'a' + (byte & 0x0f);
    }
    try std.testing.expectEqualStrings(&expected, std.mem.span(a));
    try std.testing.expectEqualStrings(std.mem.span(a), std.mem.span(b));
    try std.testing.expect(!std.mem.eql(u8, std.mem.span(a), std.mem.span(other)));
}

test "paths inside the extension stay inside it" {
    try std.testing.expect(safe("content/main.js"));
    try std.testing.expect(!safe("../secret"));
    try std.testing.expect(!safe("a/../../b"));
    try std.testing.expect(!safe("/etc/passwd"));
    try std.testing.expect(!safe(""));
}

test "all_urls covers web and file pages" {
    const list: *c.GPtrArray = c.g_ptr_array_new_with_free_func(c.g_free) orelse return error.OutOfMemory;
    defer c.g_ptr_array_unref(list);
    const shorthand = "<all_urls>";
    fotone_extension_pattern(list, &.{ .data = shorthand.ptr, .length = shorthand.len });
    const expected = [_][]const u8{ "http://*/*", "https://*/*", "file:///*" };
    try std.testing.expectEqual(expected.len, list.len);
    for (expected, 0..) |name, index| {
        const pattern: [*:0]const u8 = @ptrCast(list.pdata[index]);
        try std.testing.expectEqualStrings(name, std.mem.span(pattern));
    }
}

test "storage keeps json values by key" {
    const Cleanup = struct {
        extern "c" fn unlink([*:0]const u8) c_int;
        extern "c" fn rmdir([*:0]const u8) c_int;
    };
    const directory = c.g_dir_make_tmp("fotone-extension-storage-XXXXXX", null) orelse return error.OutOfMemory;
    defer c.g_free(directory);
    defer _ = Cleanup.rmdir(directory);
    const path = c.g_build_filename(directory, "storage.json", @as([*c]const u8, null));
    defer c.g_free(path);
    defer _ = Cleanup.unlink(path);
    const store = fotone_extension_storage_open(c.g_strdup(path));
    defer fotone_extension_storage_close(store);

    const Request = struct {
        fn expect(state: *Storage, input: []const u8, expected: []const u8) !void {
            var messaging: c_int = 0;
            const response = extensionRequest(state, input, &messaging) orelse return error.MissingResponse;
            defer _ = c.g_string_free(response, 1);
            try std.testing.expectEqual(@as(c_int, 0), messaging);
            try std.testing.expectEqualStrings(expected, response.str[0..response.len]);
        }
    };
    try Request.expect(store, "{\"op\":\"set\",\"items\":{\"n\":41,\"s\":\"x\",\"o\":{\"b\":[1,2],\"a\":true}}}", "{}");
    try Request.expect(store, "{\"op\":\"set\",\"items\":{\"n\":42}}", "{}");
    try Request.expect(store, "{\"op\":\"get\",\"keys\":[\"n\",\"o\",\"missing\"]}", "{\"items\":{\"n\":42,\"o\":{\"b\":[1,2],\"a\":true}}}");
    try Request.expect(store, "{\"op\":\"remove\",\"keys\":[\"s\"]}", "{}");
    const reloaded = fotone_extension_storage_open(c.g_strdup(path));
    defer fotone_extension_storage_close(reloaded);
    try Request.expect(reloaded, "{\"op\":\"get\"}", "{\"items\":{\"n\":42,\"o\":{\"b\":[1,2],\"a\":true}}}");
}
