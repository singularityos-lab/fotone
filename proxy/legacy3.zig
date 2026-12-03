const std = @import("std");
const c = @import("c.zig").c;

extern fn webkit_process_model_get_type() c.GType;
extern fn webkit_plugin_error_quark() c.GQuark;

test "legacy enums register with their GTK values" {
    const k: *c.GEnumClass = @ptrCast(@alignCast(c.g_type_class_ref(webkit_process_model_get_type())));
    defer c.g_type_class_unref(k);
    try std.testing.expectEqual(@as(c_int, 1), c.g_enum_get_value_by_nick(k, "multiple-secondary-processes").*.value);
    try std.testing.expect(webkit_plugin_error_quark() != 0);
}
