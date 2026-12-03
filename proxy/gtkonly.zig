const std = @import("std");
const c = @import("c.zig").c;

pub extern fn webkit_settings_get_type() c.GType;
pub extern fn webkit_window_properties_get_type() c.GType;
pub extern fn webkit_file_chooser_request_get_type() c.GType;
pub extern fn webkit_favicon_database_get_type() c.GType;
extern fn webkit_context_menu_action_get_type() c.GType;

fn gtkIndex(klass: *c.GEnumClass, name: [*:0]const u8) ?c_int {
    const value = c.g_enum_get_value_by_name(klass, name);
    return if (value) |v| v.*.value else null;
}

test "context menu actions keep their GTK numbers" {
    const klass: *c.GEnumClass = @ptrCast(@alignCast(c.g_type_class_ref(webkit_context_menu_action_get_type()).?));
    defer c.g_type_class_unref(klass);
    try std.testing.expectEqual(@as(?c_int, 8), gtkIndex(klass, "WEBKIT_CONTEXT_MENU_ACTION_COPY_IMAGE_URL_TO_CLIPBOARD"));
    try std.testing.expectEqual(@as(?c_int, 45), gtkIndex(klass, "WEBKIT_CONTEXT_MENU_ACTION_PASTE_AS_PLAIN_TEXT"));
    try std.testing.expectEqual(@as(?c_int, 10000), gtkIndex(klass, "WEBKIT_CONTEXT_MENU_ACTION_CUSTOM"));
    try std.testing.expectEqual(@as(?c_int, null), gtkIndex(klass, "WEBKIT_CONTEXT_MENU_ACTION_NOPE"));
}
