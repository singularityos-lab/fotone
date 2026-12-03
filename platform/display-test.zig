const std = @import("std");
const c = @import("c.zig").c;
test "display keeps the formats the host offers" {
    const d = c.fotone_display_new(null);
    defer c.g_object_unref(d);
    c.fotone_display_add_format(d, 0x34325258, 0);
    c.fotone_display_add_format(d, 0x34325241, 0x00ffffffffffffff);
    const instance: *c.GTypeInstance = @ptrCast(@alignCast(d));
    const klass: *c.WPEDisplayClass = @ptrCast(@alignCast(instance.g_class));
    const formats = klass.get_preferred_buffer_formats.?(d) orelse return error.NoFormats;
    defer c.g_object_unref(formats);
    try std.testing.expectEqual(@as(c.guint, 2), c.wpe_buffer_formats_get_group_n_formats(formats, 0));
}

test "display offers one screen at the monitor rate" {
    const d = c.fotone_display_new(null);
    defer c.g_object_unref(d);
    try std.testing.expectEqual(@as(c.guint, 1), c.wpe_display_get_n_screens(d));
    c.fotone_display_set_screen(d, 1920, 1200, 1.25);
    c.fotone_display_set_output(d, null, 120000);
    const s = c.wpe_display_get_screen(d, 0);
    try std.testing.expectEqual(@as(c_int, 120000), c.wpe_screen_get_refresh_rate(s));
    try std.testing.expectEqual(@as(c_int, 1920), c.wpe_screen_get_width(s));
    try std.testing.expect(c.wpe_screen_get_sync_observer(s) != null);
}
