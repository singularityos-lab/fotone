const std = @import("std");
const c = @import("c.zig").c;
fn grant(_: ?*c.WPEToplevel, on: c.gboolean, data: c.gpointer) callconv(.c) c.gboolean {
    @as(*c.gboolean, @ptrCast(@alignCast(data))).* = on;
    return 1;
}

test "fullscreen requests reach the host and the state comes back" {
    const d = c.fotone_display_new(null);
    defer c.g_object_unref(d);
    const t: [*c]c.WPEToplevel = @ptrCast(@alignCast(c.g_object_new(c.fotone_toplevel_get_type(), "display", d, @as(?*anyopaque, null))));
    defer c.g_object_unref(t);
    var asked: c.gboolean = 0;
    c.fotone_toplevel_set_fullscreen_func(t, grant, &asked, null);
    try std.testing.expect(c.wpe_toplevel_fullscreen(t) != 0);
    try std.testing.expectEqual(@as(c.gboolean, 1), asked);
    c.fotone_toplevel_set_fullscreened(t, 1);
    try std.testing.expect(c.wpe_toplevel_get_state(t) & c.WPE_TOPLEVEL_STATE_FULLSCREEN != 0);
    c.fotone_toplevel_set_fullscreened(t, 0);
    try std.testing.expect(c.wpe_toplevel_get_state(t) & c.WPE_TOPLEVEL_STATE_FULLSCREEN == 0);
}

test "configure records the size the widget allocates" {
    const d = c.fotone_display_new(null);
    defer c.g_object_unref(d);
    const t: [*c]c.WPEToplevel = @ptrCast(@alignCast(c.g_object_new(c.fotone_toplevel_get_type(), "display", d, @as(?*anyopaque, null))));
    defer c.g_object_unref(t);
    c.fotone_toplevel_configure(t, 800, 600, 1.25);
    var w: c_int = 0;
    var h: c_int = 0;
    c.wpe_toplevel_get_size(t, &w, &h);
    try std.testing.expectEqual(@as(c_int, 800), w);
    try std.testing.expectEqual(@as(c_int, 600), h);
    try std.testing.expectEqual(@as(f64, 1.25), c.wpe_toplevel_get_scale(t));
}
