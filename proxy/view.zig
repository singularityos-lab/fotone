const std = @import("std");
const c = @import("c.zig").c;

const Fn = ?*const anyopaque;

pub const Base = extern struct {
    parent: c.SitWidget,
    priv: ?*anyopaque,
};

pub const BaseClass = extern struct {
    parent: c.SitWidgetClass,
    reserved: [4]Fn,
};

pub const View = extern struct {
    parent: Base,
    priv: ?*anyopaque,
};

pub const ViewClass = extern struct {
    parent: BaseClass,
    load_changed: Fn,
    load_failed: Fn,
    create: Fn,
    ready_to_show: Fn,
    run_as_modal: Fn,
    close: Fn,
    script_dialog: Fn,
    decide_policy: Fn,
    permission_request: Fn,
    mouse_target_changed: Fn,
    print: Fn,
    resource_load_started: Fn,
    enter_fullscreen: Fn,
    leave_fullscreen: Fn,
    run_file_chooser: Fn,
    context_menu: Fn,
    context_menu_dismissed: Fn,
    submit_form: Fn,
    insecure_content_detected: Fn,
    web_process_crashed: Fn,
    authenticate: Fn,
    load_failed_with_tls_errors: Fn,
    show_notification: Fn,
    run_color_chooser: Fn,
    show_option_menu: Fn,
    web_process_terminated: Fn,
    user_message_received: Fn,
    query_permission_state: Fn,
    reserved: [31]Fn,
};

pub fn colorToRgba(color: c.WebKitColor) c.GdkRGBA {
    return .{ .red = @floatCast(color.red), .green = @floatCast(color.green), .blue = @floatCast(color.blue), .alpha = @floatCast(color.alpha) };
}

pub fn rgbaToColor(rgba: c.GdkRGBA) c.WebKitColor {
    return .{ .red = rgba.red, .green = rgba.green, .blue = rgba.blue, .alpha = rgba.alpha };
}

test "class layouts match WebKitGTK 6.0" {
    try std.testing.expectEqual(@as(usize, 440), @sizeOf(BaseClass));
    try std.testing.expectEqual(@as(usize, 912), @sizeOf(ViewClass));
    try std.testing.expectEqual(@sizeOf(c.SitWidget) + 16, @sizeOf(View));
}

test "colors convert between the GTK and WPE structs" {
    const rgba = colorToRgba(.{ .red = 0.25, .green = 0.5, .blue = 0.75, .alpha = 1 });
    try std.testing.expectEqual(@as(f32, 0.5), rgba.green);
    try std.testing.expectEqual(@as(f64, 0.75), rgbaToColor(rgba).blue);
}
