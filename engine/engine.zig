const std = @import("std");
const c = @cImport({
    @cUndef("_FORTIFY_SOURCE");
    @cInclude("engine.h");
});

extern fn fotone_proxy_engine_symbol([*:0]const u8) *anyopaque;
extern fn fotone_proxy_engine_view_type() c.GType;

pub fn lookup(comptime name: [:0]const u8, comptime F: type) *const F {
    return @ptrCast(@alignCast(fotone_proxy_engine_symbol(name)));
}

pub const viewType = fotone_proxy_engine_view_type;

test "lookups with the same signature keep their own symbol" {
    const F = fn () callconv(.c) c.GType;
    const view = lookup("webkit_web_view_get_type", F);
    const settings = lookup("webkit_settings_get_type", F);
    try std.testing.expect(view != settings);
    try std.testing.expectEqualStrings("FotoneWebKitWebView", std.mem.span(c.g_type_name(view())));
    try std.testing.expectEqualStrings("WebKitSettings", std.mem.span(c.g_type_name(settings())));
}
