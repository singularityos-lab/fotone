const std = @import("std");
const c = @import("c.zig").c;

const Dirs = extern struct {
    paths: [11][*c]u8,
    ephemeral: bool,
};

const Kind = enum(c_int) { unknown, string, boolean, double };

extern fn fotone_proxy_legacy_to_engine_kinds(kinds: c_uint) c_uint;
extern fn fotone_proxy_engine_to_legacy_kinds(kinds: c_uint) c_uint;
extern fn fotone_proxy_legacy_js_box(value: ?*anyopaque) bool;
extern fn fotone_proxy_legacy_js_new(value: ?*c.JSCValue) ?*anyopaque;
extern fn fotone_proxy_legacy_dirs_kind(name: [*c]const u8) Kind;
extern fn fotone_proxy_legacy_dirs_new() ?*Dirs;
extern fn fotone_proxy_legacy_dirs_free(dirs: *Dirs) void;
extern fn fotone_proxy_legacy_dirs_set(dirs: *Dirs, name: [*c]const u8, path: [*c]const u8) void;
extern fn fotone_proxy_legacy_bind_manager(ctx: ?*c.WebKitWebContext, m: *c.WebKitWebsiteDataManager) void;
extern fn fotone_proxy_legacy_context_for(session: ?*c.WebKitNetworkSession) ?*c.WebKitWebContext;
extern fn webkit_website_data_manager_get_local_storage_directory(m: ?*c.WebKitWebsiteDataManager) [*c]const u8;
extern fn webkit_javascript_result_get_js_value(p: ?*anyopaque) ?*c.JSCValue;
extern fn webkit_javascript_result_unref(p: ?*anyopaque) void;
pub extern fn webkit_web_context_get_website_data_manager(ctx: ?*c.WebKitWebContext) ?*c.WebKitWebsiteDataManager;
pub extern fn webkit_web_context_get_use_system_appearance_for_scrollbars(ctx: ?*c.WebKitWebContext) c.gboolean;
pub extern fn webkit_web_context_set_use_system_appearance_for_scrollbars(ctx: ?*c.WebKitWebContext, on: c.gboolean) void;

const engineTypes = fotone_proxy_legacy_to_engine_kinds;
const legacyTypes = fotone_proxy_engine_to_legacy_kinds;
const resultOf = fotone_proxy_legacy_js_box;
const newResult = fotone_proxy_legacy_js_new;
const kindOf = fotone_proxy_legacy_dirs_kind;
const newDirs = fotone_proxy_legacy_dirs_new;
const freeDirs = fotone_proxy_legacy_dirs_free;
const setDir = fotone_proxy_legacy_dirs_set;
pub const bindManager = fotone_proxy_legacy_bind_manager;
pub const contextOf = fotone_proxy_legacy_context_for;
pub const localStorageDirectory = webkit_website_data_manager_get_local_storage_directory;

test "website data types translate between the two numberings" {
    try std.testing.expectEqual(@as(c_uint, 64), engineTypes(256));
    try std.testing.expectEqual(@as(c_uint, 4095), engineTypes(16383));
    try std.testing.expectEqual(@as(c_uint, 0), engineTypes(32 | 128));
    try std.testing.expectEqual(@as(c_uint, 256 | 1), legacyTypes(64 | 1));
    try std.testing.expectEqual(@as(c_uint, 16383 & ~@as(c_uint, 32 | 128)), legacyTypes(4095));
}

test "a JSC value passes where a JavaScript result is expected" {
    const ctx = c.jsc_context_new();
    defer c.g_object_unref(ctx);
    const v = c.jsc_value_new_number(ctx, 42);
    try std.testing.expect(!resultOf(v));
    try std.testing.expect(webkit_javascript_result_get_js_value(v) == v);
    const r = newResult(@ptrCast(c.g_object_ref(v)));
    try std.testing.expect(webkit_javascript_result_get_js_value(r) == v);
    webkit_javascript_result_unref(r);
    c.g_object_unref(v);
}

test "legacy data manager properties have known value types" {
    try std.testing.expectEqual(Kind.string, kindOf("base-data-directory"));
    try std.testing.expectEqual(Kind.string, kindOf("websql-directory"));
    try std.testing.expectEqual(Kind.boolean, kindOf("is-ephemeral"));
    try std.testing.expectEqual(Kind.double, kindOf("total-storage-ratio"));
    try std.testing.expectEqual(Kind.unknown, kindOf("bogus"));
}

test "a legacy directory lands in its field" {
    const d = newDirs() orelse return error.OutOfMemory;
    defer freeDirs(d);
    setDir(d, "local-storage-directory", "/tmp/x");
    try std.testing.expectEqualStrings("/tmp/x", std.mem.span(d.paths[2]));
}
