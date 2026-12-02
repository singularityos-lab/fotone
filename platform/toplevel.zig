const std = @import("std");
const c = @import("c.zig").c;
const g = @import("gobject.zig");
const display = @import("display.zig");

pub const FullscreenFunc = ?*const fn (?*c.WPEToplevel, c.gboolean, c.gpointer) callconv(.c) c.gboolean;

const Fullscreen = extern struct {
    callback: FullscreenFunc,
    data: c.gpointer,
    destroy: c.GDestroyNotify,
};

pub const Toplevel = extern struct {
    parent: c.WPEToplevel,
    fullscreen: Fullscreen,
};

const Class = extern struct {
    parent: c.WPEToplevelClass,
};

var once: g.Once = .{};

pub fn getType() c.GType {
    return once.get(make);
}

fn make() c.GType {
    return g.register(c.wpe_toplevel_get_type(), "FotoneToplevel", Class, Toplevel, classInit, null);
}

fn resize(_: [*c]c.WPEToplevel, _: c_int, _: c_int) callconv(.c) c.gboolean {
    return 0;
}

fn of(p: anytype) *Toplevel {
    return @ptrCast(@alignCast(p));
}

fn setFullscreen(toplevel: [*c]c.WPEToplevel, on: c.gboolean) callconv(.c) c.gboolean {
    return fotone_platform_request_fullscreen(&of(toplevel).fullscreen, toplevel, on);
}

fn getScreen(toplevel: [*c]c.WPEToplevel) callconv(.c) [*c]c.WPEScreen {
    const s = display.screenOf(c.wpe_toplevel_get_display(toplevel)) orelse return null;
    return &s.parent;
}

var parent_class: ?*c.GObjectClass = null;

fn dispose(o: [*c]c.GObject) callconv(.c) void {
    fotone_platform_clear_handler(&of(o).fullscreen);
    parent_class.?.dispose.?(o);
}

fn classInit(klass: c.gpointer, _: c.gpointer) callconv(.c) void {
    parent_class = @ptrCast(@alignCast(c.g_type_class_peek_parent(klass)));
    g.objectClass(klass).dispose = dispose;
    const tc: *c.WPEToplevelClass = @ptrCast(@alignCast(klass));
    tc.resize = resize;
    tc.set_fullscreen = setFullscreen;
    tc.get_screen = getScreen;
}

const Size = extern struct { w: c_int, h: c_int };

extern fn fotone_platform_configure([*c]c.WPEToplevel, c_int, c_int, f64) void;
extern fn fotone_platform_resize_view(?*c.WPEToplevel, ?*c.WPEView, c.gpointer) c.gboolean;
extern fn fotone_platform_request_fullscreen(*const Fullscreen, [*c]c.WPEToplevel, c.gboolean) c.gboolean;
extern fn fotone_platform_clear_handler(*Fullscreen) void;
extern fn fotone_platform_set_handler(*Fullscreen, FullscreenFunc, c.gpointer, c.GDestroyNotify) void;
extern fn fotone_platform_set_fullscreened([*c]c.WPEToplevel, c.gboolean) void;

fn resizeViews(toplevel: [*c]c.WPEToplevel, size: *Size) callconv(.c) void {
    c.wpe_toplevel_foreach_view(toplevel, @ptrCast(&fotone_platform_resize_view), size);
}

fn callFullscreen(func: FullscreenFunc, toplevel: [*c]c.WPEToplevel, on: c.gboolean, data: c.gpointer) callconv(.c) c.gboolean {
    return func.?(toplevel, on, data);
}

fn destroyFullscreen(destroy: c.GDestroyNotify, data: c.gpointer) callconv(.c) void {
    destroy.?(data);
}

comptime {
    std.debug.assert(c.WPE_TOPLEVEL_STATE_FULLSCREEN == 1);
    std.debug.assert(@sizeOf(Fullscreen) == 24);
    std.debug.assert(@offsetOf(Fullscreen, "data") == 8);
    std.debug.assert(@offsetOf(Fullscreen, "destroy") == 16);
    @export(&resizeViews, .{ .name = "fotone_platform_resize_views", .visibility = .hidden });
    @export(&callFullscreen, .{ .name = "fotone_platform_call_fullscreen", .visibility = .hidden });
    @export(&destroyFullscreen, .{ .name = "fotone_platform_destroy_handler", .visibility = .hidden });
}

pub export fn fotone_toplevel_get_type() c.GType {
    return getType();
}

pub export fn fotone_toplevel_configure(toplevel: [*c]c.WPEToplevel, width: c_int, height: c_int, scale: f64) void {
    fotone_platform_configure(toplevel, width, height, scale);
}

pub export fn fotone_toplevel_set_fullscreen_func(toplevel: [*c]c.WPEToplevel, func: FullscreenFunc, data: c.gpointer, destroy: c.GDestroyNotify) void {
    fotone_platform_set_handler(&of(toplevel).fullscreen, func, data, destroy);
}

pub export fn fotone_toplevel_set_fullscreened(toplevel: [*c]c.WPEToplevel, on: c.gboolean) void {
    fotone_platform_set_fullscreened(toplevel, on);
}

fn grant(_: ?*c.WPEToplevel, on: c.gboolean, data: c.gpointer) callconv(.c) c.gboolean {
    @as(*c.gboolean, @ptrCast(@alignCast(data))).* = on;
    return 1;
}

test "fullscreen requests reach the host and the state comes back" {
    const d = @import("display.zig").fotone_display_new(null);
    defer c.g_object_unref(d);
    const t: [*c]c.WPEToplevel = @ptrCast(@alignCast(c.g_object_new(getType(), "display", d, @as(?*anyopaque, null))));
    defer c.g_object_unref(t);
    var asked: c.gboolean = 0;
    fotone_toplevel_set_fullscreen_func(t, grant, &asked, null);
    try std.testing.expect(c.wpe_toplevel_fullscreen(t) != 0);
    try std.testing.expectEqual(@as(c.gboolean, 1), asked);
    fotone_toplevel_set_fullscreened(t, 1);
    try std.testing.expect(c.wpe_toplevel_get_state(t) & c.WPE_TOPLEVEL_STATE_FULLSCREEN != 0);
    fotone_toplevel_set_fullscreened(t, 0);
    try std.testing.expect(c.wpe_toplevel_get_state(t) & c.WPE_TOPLEVEL_STATE_FULLSCREEN == 0);
}

test "configure records the size the widget allocates" {
    const d = @import("display.zig").fotone_display_new(null);
    defer c.g_object_unref(d);
    const t: [*c]c.WPEToplevel = @ptrCast(@alignCast(c.g_object_new(getType(), "display", d, @as(?*anyopaque, null))));
    defer c.g_object_unref(t);
    fotone_toplevel_configure(t, 800, 600, 1.25);
    var w: c_int = 0;
    var h: c_int = 0;
    c.wpe_toplevel_get_size(t, &w, &h);
    try std.testing.expectEqual(@as(c_int, 800), w);
    try std.testing.expectEqual(@as(c_int, 600), h);
    try std.testing.expectEqual(@as(f64, 1.25), c.wpe_toplevel_get_scale(t));
}
