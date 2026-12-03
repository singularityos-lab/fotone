const std = @import("std");
const c = @import("c.zig").c;

extern fn fotone_proxy3_modifiers(c.GdkModifierType) c.WPEModifiers;

const Fn = ?*const anyopaque;

pub const Base = extern struct {
    parent: c.GtkContainer,
    priv: ?*anyopaque,
};

pub const ContainerClass = extern struct {
    parent: c.GtkWidgetClass,
    add: Fn,
    remove: Fn,
    check_resize: Fn,
    forall: ?*const fn ([*c]c.GtkContainer, c.gboolean, c.GtkCallback, c.gpointer) callconv(.c) void,
    set_focus_child: Fn,
    child_type: Fn,
    composite_name: Fn,
    set_child_property: Fn,
    get_child_property: Fn,
    get_path_for_child: Fn,
    flags: c_uint,
    reserved: [8]Fn,
};

pub const BaseClass = extern struct {
    parent: ContainerClass,
    reserved: [4]Fn,
};

pub const View = extern struct {
    parent: Base,
    priv: *Priv,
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
};

const MAX_CONSTRUCT = 16;

pub const Priv = extern struct {
    web: ?*c.GObject,
    view: ?*c.WPEView,
    toplevel: ?*c.WPEToplevel,
    surface: ?*c.cairo_surface_t,
    favicon: ?*c.cairo_surface_t,
    clock: ?*c.GdkFrameClock,
    paint: c.gulong,
    fresh: c.gboolean,
    n: c.guint,
    names: [MAX_CONSTRUCT + 1][*c]const u8,
    values: [MAX_CONSTRUCT + 1]c.GValue,
};

test "class layouts match WebKitGTK 4.1" {
    try std.testing.expectEqual(@as(usize, 1008), @sizeOf(BaseClass));
    try std.testing.expectEqual(@as(usize, 1232), @sizeOf(ViewClass));
    try std.testing.expectEqual(@as(usize, 48), @sizeOf(Base));
    try std.testing.expectEqual(@as(usize, 56), @sizeOf(View));
}

test "modifier masks map to WPE modifiers" {
    try std.testing.expectEqual(@as(c_uint, c.WPE_MODIFIER_KEYBOARD_CONTROL | c.WPE_MODIFIER_KEYBOARD_ALT), fotone_proxy3_modifiers(c.GDK_CONTROL_MASK | c.GDK_MOD1_MASK));
    try std.testing.expectEqual(@as(c_uint, 0), fotone_proxy3_modifiers(0));
}
