const std = @import("std");
const c = @import("c.zig").c;

extern fn fotone_print_pages(c_int, c_int, f64, f64) c_int;
extern fn fotone_input_modifiers(c.GdkModifierType) c.WPEModifiers;
extern fn fotone_input_zoom(f64) f64;
extern fn fotone_input_swipe(f64) c_int;

test {
    _ = @import("tests/native-files.zig");
    _ = @import("tests/native-contacts.zig");
    _ = @import("tests/native-authenticator.zig");
    _ = @import("tests/native-webapp.zig");
    _ = @import("tests/native-dnr.zig");
    _ = @import("tests/native-extensions.zig");
    _ = @import("tests/native-widevine.zig");
}

test "gestures clamp zoom and need a long swipe" {
    try std.testing.expectEqual(@as(f64, 5.0), fotone_input_zoom(9));
    try std.testing.expectEqual(@as(f64, 0.3), fotone_input_zoom(0.1));
    try std.testing.expectEqual(@as(c_int, 1), fotone_input_swipe(200));
    try std.testing.expectEqual(@as(c_int, 2), fotone_input_swipe(-200));
    try std.testing.expectEqual(@as(c_int, 0), fotone_input_swipe(40));
}

test "modifiers map onto the WPE bits" {
    try std.testing.expectEqual(@as(c.WPEModifiers, c.WPE_MODIFIER_KEYBOARD_CONTROL | c.WPE_MODIFIER_POINTER_BUTTON1), fotone_input_modifiers(c.GDK_CONTROL_MASK | c.GDK_BUTTON1_MASK));
    try std.testing.expectEqual(@as(c.WPEModifiers, c.WPE_MODIFIER_KEYBOARD_META), fotone_input_modifiers(c.GDK_SUPER_MASK));
}

test "documents are split across pages at the printed width" {
    try std.testing.expectEqual(@as(c_int, 1), fotone_print_pages(800, 600, 500, 700));
    try std.testing.expectEqual(@as(c_int, 3), fotone_print_pages(800, 3000, 500, 700));
    try std.testing.expectEqual(@as(c_int, 1), fotone_print_pages(0, 0, 500, 700));
}

const DevtoolsTarget = extern struct {
    offset: usize,
    length: usize,
};

extern fn fotone_devtools_valid_address([*]const u8, usize) bool;
extern fn fotone_devtools_mime([*]const u8, usize) [*:0]const u8;
extern fn fotone_devtools_targets([*]const u8, usize, [*]const u8, usize, [*]DevtoolsTarget, usize) usize;

fn devtoolsValidAddress(s: []const u8) bool {
    return fotone_devtools_valid_address(s.ptr, s.len);
}

extern fn fotone_devtools_loopback_address() ?[*:0]u8;

fn devtoolsTargets(html: []const u8, uri: []const u8, out: [][]const u8) usize {
    var found: [16]DevtoolsTarget = undefined;
    const count = fotone_devtools_targets(html.ptr, html.len, uri.ptr, uri.len, &found, @min(out.len, found.len));
    for (out[0..count], found[0..count]) |*path, target|
        path.* = html[target.offset..][0..target.length];
    return count;
}

test "devtools need a host and a port" {
    try std.testing.expect(devtoolsValidAddress("127.0.0.1:9222"));
    try std.testing.expect(!devtoolsValidAddress("127.0.0.1"));
    try std.testing.expect(!devtoolsValidAddress(":9222"));
    try std.testing.expect(!devtoolsValidAddress("localhost:0"));
}

test "a free loopback port is found" {
    const generated = fotone_devtools_loopback_address() orelse return error.NoLoopbackPort;
    defer c.g_free(generated);
    try std.testing.expect(std.mem.startsWith(u8, std.mem.span(generated), "127.0.0.1:"));
    try std.testing.expect(devtoolsValidAddress(std.mem.span(generated)));
}

test "the inspector page lists the page being inspected first" {
    const html = "<div class=\"targeturl\">https://a.org/</div><a href=\"/socket/1/1/WebPage\">x</a>" ++
        "<div class=\"targeturl\">https://b.org/</div><a href=\"/socket/1/2/WebPage\">y</a>";
    var out: [4][]const u8 = undefined;
    const n = devtoolsTargets(html, "https://b.org/", &out);
    try std.testing.expectEqual(@as(usize, 1), n);
    try std.testing.expectEqualStrings("/socket/1/2/WebPage", out[0]);
    try std.testing.expectEqual(@as(usize, 2), devtoolsTargets(html, "https://c.org/", &out));
    try std.testing.expectEqualStrings("text/javascript", std.mem.span(fotone_devtools_mime("core/sdk.js", "core/sdk.js".len)));
    try std.testing.expectEqualStrings("font/woff2", std.mem.span(fotone_devtools_mime("a.woff2", "a.woff2".len)));
}

pub const std_options: @import("std").Options = .{ .signal_stack_size = null };
