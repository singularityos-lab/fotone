const std = @import("std");
const c = @import("c.zig").c;
const g = @import("gobject.zig");

pub const FrameFunc = ?*const fn (?*c.WPEView, ?*c.WPEBuffer, c.gpointer) callconv(.c) void;
pub const CursorFunc = ?*const fn (?*c.WPEView, [*c]const u8, ?*c.GBytes, c.guint, c.guint, c.guint, c.guint, c.guint, c.gpointer) callconv(.c) void;
pub const AccessibleFunc = ?*const fn (?*c.WPEView, [*c]const u8, c.gpointer) callconv(.c) void;

const FrameHandler = extern struct {
    callback: FrameFunc,
    data: c.gpointer,
    destroy: c.GDestroyNotify,
};

const FrameState = extern struct {
    handler: FrameHandler,
    pending: ?*c.WPEBuffer,
    shown: ?*c.WPEBuffer,
    n_damage: c.guint,
};

const AccessibleHandler = extern struct {
    callback: AccessibleFunc,
    data: c.gpointer,
    destroy: c.GDestroyNotify,
};

const AccessibleState = extern struct {
    object: ?*Accessible,
    plug: [*c]u8,
    handler: AccessibleHandler,
};

const CursorHandler = extern struct {
    callback: CursorFunc,
    data: c.gpointer,
};

pub const View = extern struct {
    parent: c.WPEView,
    frames: FrameState,
    accessible: AccessibleState,
    damage: [max_damage]c.WPERectangle,
    cursor: CursorHandler,
};

const max_damage = 16;

const Accessible = extern struct {
    parent: c.GObject,
    view: ?*View,
};

const AccessibleClass = extern struct {
    parent: c.GObjectClass,
};

var accessible_once: g.Once = .{};

fn accessibleType() c.GType {
    return accessible_once.get(makeAccessible);
}

fn makeAccessible() c.GType {
    const t = g.register(c.g_object_get_type(), "FotoneViewAccessible", AccessibleClass, Accessible, null, null);
    const info: c.GInterfaceInfo = .{ .interface_init = accessibleIfaceInit, .interface_finalize = null, .interface_data = null };
    c.g_type_add_interface_static(t, c.wpe_view_accessible_get_type(), &info);
    return t;
}

fn bind(a: ?*c.WPEViewAccessible, plug: [*c]const u8) callconv(.c) void {
    const acc: *Accessible = @ptrCast(@alignCast(a));
    const v = acc.view orelse return;
    fotone_platform_bind_accessible(&v.accessible, &v.parent, plug);
}

fn accessibleIfaceInit(iface: c.gpointer, _: c.gpointer) callconv(.c) void {
    const i: *c.WPEViewAccessibleInterface = @ptrCast(@alignCast(iface));
    i.bind = bind;
}

fn getAccessible(view: [*c]c.WPEView) callconv(.c) ?*c.WPEViewAccessible {
    const v = of(view);
    return fotone_platform_get_accessible(&v.accessible, view);
}

const Class = extern struct {
    parent: c.WPEViewClass,
};

var parent_class: ?*c.GObjectClass = null;
var once: g.Once = .{};

pub fn getType() c.GType {
    return once.get(make);
}

fn make() c.GType {
    return g.register(c.wpe_view_get_type(), "FotoneView", Class, View, classInit, null);
}

fn of(p: anytype) *View {
    return @ptrCast(@alignCast(p));
}

fn toplevelChanged(v: ?*c.WPEView, _: ?*c.GParamSpec, _: c.gpointer) callconv(.c) void {
    fotone_platform_view_toplevel_changed(v);
}

fn constructed(o: [*c]c.GObject) callconv(.c) void {
    parent_class.?.constructed.?(o);
    _ = c.g_signal_connect_data(o, "notify::toplevel", @ptrCast(&toplevelChanged), null, null, 0);
}

fn dispose(o: [*c]c.GObject) callconv(.c) void {
    const v = of(o);
    fotone_platform_clear_handler(&v.frames.handler);
    fotone_platform_release_accessible(&v.accessible);
    fotone_platform_release_frames(&v.frames);
    parent_class.?.dispose.?(o);
}

extern fn fotone_platform_view_toplevel_changed(?*c.WPEView) void;
extern fn fotone_platform_present(*FrameState, [*c]c.WPEView) void;
extern fn fotone_platform_render_frame(*FrameState, [*c]c.WPEView, [*c]c.WPEBuffer, [*]c.WPERectangle, [*c]const c.WPERectangle, c.guint) c.gboolean;
extern fn fotone_platform_release_frames(*FrameState) void;
extern fn fotone_platform_set_handler(*FrameHandler, FrameFunc, c.gpointer, c.GDestroyNotify) void;
extern fn fotone_platform_clear_handler(*FrameHandler) void;

fn callFrame(func: FrameFunc, view: [*c]c.WPEView, buffer: [*c]c.WPEBuffer, data: c.gpointer) callconv(.c) void {
    func.?(view, buffer, data);
}

comptime {
    std.debug.assert(@sizeOf(FrameHandler) == 24);
    std.debug.assert(@offsetOf(FrameState, "pending") == 24);
    std.debug.assert(@offsetOf(FrameState, "n_damage") == 40);
    std.debug.assert(@sizeOf(c.WPERectangle) == 16);
    @export(&callFrame, .{ .name = "fotone_platform_call_frame", .visibility = .hidden });
}

fn renderBuffer(view: [*c]c.WPEView, buffer: [*c]c.WPEBuffer, rects: [*c]const c.WPERectangle, n: c.guint, _: [*c][*c]c.GError) callconv(.c) c.gboolean {
    const v = of(view);
    return fotone_platform_render_frame(&v.frames, view, buffer, &v.damage, rects, n);
}

extern fn fotone_platform_bind_accessible(*AccessibleState, [*c]c.WPEView, [*c]const u8) void;
extern fn fotone_platform_get_accessible(*AccessibleState, [*c]c.WPEView) ?*c.WPEViewAccessible;
extern fn fotone_platform_set_accessible(*AccessibleState, [*c]c.WPEView, AccessibleFunc, c.gpointer, c.GDestroyNotify) void;
extern fn fotone_platform_release_accessible(*AccessibleState) void;
extern fn fotone_platform_set_cursor(*CursorHandler, CursorFunc, c.gpointer) void;
extern fn fotone_platform_cursor_name(*const CursorHandler, [*c]c.WPEView, [*c]const u8) void;
extern fn fotone_platform_cursor_image(*const CursorHandler, [*c]c.WPEView, ?*c.GBytes, c.guint, c.guint, c.guint, c.guint, c.guint) void;

fn newAccessible(view: [*c]c.WPEView) callconv(.c) *Accessible {
    const a: *Accessible = @ptrCast(@alignCast(c.g_object_new(accessibleType(), @as([*c]const u8, null))));
    a.view = of(view);
    return a;
}

fn detachAccessible(a: *Accessible) callconv(.c) void {
    a.view = null;
}

fn callAccessible(func: AccessibleFunc, view: [*c]c.WPEView, plug: [*c]const u8, data: c.gpointer) callconv(.c) void {
    func.?(view, plug, data);
}

fn callCursor(func: CursorFunc, view: [*c]c.WPEView, name: [*c]const u8, bytes: ?*c.GBytes, width: c.guint, height: c.guint, stride: c.guint, x: c.guint, y: c.guint, data: c.gpointer) callconv(.c) void {
    func.?(view, name, bytes, width, height, stride, x, y, data);
}

comptime {
    std.debug.assert(@sizeOf(AccessibleHandler) == 24);
    std.debug.assert(@offsetOf(AccessibleState, "handler") == 16);
    std.debug.assert(@sizeOf(CursorHandler) == 16);
    @export(&newAccessible, .{ .name = "fotone_platform_new_accessible", .visibility = .hidden });
    @export(&detachAccessible, .{ .name = "fotone_platform_detach_accessible", .visibility = .hidden });
    @export(&callAccessible, .{ .name = "fotone_platform_call_accessible", .visibility = .hidden });
    @export(&callCursor, .{ .name = "fotone_platform_call_cursor", .visibility = .hidden });
}

fn setCursorFromName(view: [*c]c.WPEView, name: [*c]const u8) callconv(.c) void {
    fotone_platform_cursor_name(&of(view).cursor, view, name);
}

fn setCursorFromBytes(view: [*c]c.WPEView, bytes: ?*c.GBytes, width: c.guint, height: c.guint, stride: c.guint, x: c.guint, y: c.guint) callconv(.c) void {
    fotone_platform_cursor_image(&of(view).cursor, view, bytes, width, height, stride, x, y);
}

fn classInit(klass: c.gpointer, _: c.gpointer) callconv(.c) void {
    parent_class = @ptrCast(@alignCast(c.g_type_class_peek_parent(klass)));
    const oc = g.objectClass(klass);
    oc.constructed = constructed;
    oc.dispose = dispose;
    const vc: *c.WPEViewClass = @ptrCast(@alignCast(klass));
    vc.render_buffer = renderBuffer;
    vc.get_accessible = getAccessible;
    vc.set_cursor_from_name = setCursorFromName;
    vc.set_cursor_from_bytes = setCursorFromBytes;
}

pub export fn fotone_view_get_type() c.GType {
    return getType();
}

pub export fn fotone_view_set_frame_func(view: [*c]c.WPEView, func: FrameFunc, data: c.gpointer, destroy: c.GDestroyNotify) void {
    fotone_platform_set_handler(&of(view).frames.handler, func, data, destroy);
}

pub export fn fotone_view_get_damage(view: [*c]c.WPEView, n: [*c]c.guint) [*c]const c.WPERectangle {
    const v = of(view);
    n.* = v.frames.n_damage;
    return &v.damage;
}

pub export fn fotone_view_frame_presented(view: [*c]c.WPEView) void {
    fotone_platform_present(&of(view).frames, view);
}

pub export fn fotone_view_set_accessible_func(view: [*c]c.WPEView, func: AccessibleFunc, data: c.gpointer, destroy: c.GDestroyNotify) void {
    fotone_platform_set_accessible(&of(view).accessible, view, func, data, destroy);
}

pub export fn fotone_view_set_cursor_func(view: [*c]c.WPEView, func: CursorFunc, data: c.gpointer) void {
    fotone_platform_set_cursor(&of(view).cursor, func, data);
}

pub export fn fotone_view_get_accessible_plug(view: [*c]c.WPEView) [*c]const u8 {
    return of(view).accessible.plug;
}

test "a view without a host frame func presents at once" {
    const d = @import("display.zig").fotone_display_new(null);
    defer c.g_object_unref(d);
    const v: *View = @ptrCast(@alignCast(c.g_object_new(getType(), "display", d, @as(?*anyopaque, null))));
    defer c.g_object_unref(v);
    try std.testing.expect(v.frames.pending == null and v.frames.shown == null);
}

test "the engine binds its accessibility tree through the view" {
    const d = @import("display.zig").fotone_display_new(null);
    defer c.g_object_unref(d);
    const v: *View = @ptrCast(@alignCast(c.g_object_new(getType(), "display", d, @as(?*anyopaque, null))));
    defer c.g_object_unref(v);
    const a = c.wpe_view_get_accessible(&v.parent);
    try std.testing.expect(a != null);
    try std.testing.expect(a == c.wpe_view_get_accessible(&v.parent));
    c.wpe_view_accessible_bind(a, ":1.42:/org/a11y/atspi/accessible/1");
    try std.testing.expectEqualStrings(":1.42:/org/a11y/atspi/accessible/1", std.mem.span(fotone_view_get_accessible_plug(&v.parent)));
}
