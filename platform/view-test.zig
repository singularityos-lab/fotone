const std = @import("std");
const c = @import("c.zig").c;
const FrameSlots = extern struct {
    parent: c.WPEView,
    handler: extern struct {
        callback: c.FotoneFrameFunc,
        data: c.gpointer,
        destroy: c.GDestroyNotify,
    },
    pending: ?*c.WPEBuffer,
    shown: ?*c.WPEBuffer,
};

test "a view without a host frame func presents at once" {
    const d = c.fotone_display_new(null);
    defer c.g_object_unref(d);
    const v: [*c]c.WPEView = @ptrCast(@alignCast(c.g_object_new(c.fotone_view_get_type(), "display", d, @as(?*anyopaque, null))));
    defer c.g_object_unref(v);
    const slots: *const FrameSlots = @ptrCast(@alignCast(v));
    try std.testing.expect(slots.pending == null and slots.shown == null);
}

test "the engine binds its accessibility tree through the view" {
    const d = c.fotone_display_new(null);
    defer c.g_object_unref(d);
    const v: [*c]c.WPEView = @ptrCast(@alignCast(c.g_object_new(c.fotone_view_get_type(), "display", d, @as(?*anyopaque, null))));
    defer c.g_object_unref(v);
    const a = c.wpe_view_get_accessible(v);
    try std.testing.expect(a != null);
    try std.testing.expect(a == c.wpe_view_get_accessible(v));
    c.wpe_view_accessible_bind(a, ":1.42:/org/a11y/atspi/accessible/1");
    try std.testing.expectEqualStrings(":1.42:/org/a11y/atspi/accessible/1", std.mem.span(c.fotone_view_get_accessible_plug(v)));
}
