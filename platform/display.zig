const std = @import("std");
const c = @import("c.zig").c;
const g = @import("gobject.zig");
const view = @import("view.zig");
const toplevel = @import("toplevel.zig");
const screen = @import("screen.zig");

const DisplayState = extern struct {
    node: [*c]u8,
    drm: ?*c.WPEDRMDevice,
    gbm: ?*c.struct_gbm_device,
    fd: c_int,
    formats: [*c]c.GArray,
    keymap: ?*c.WPEKeymap,
    screen: ?*screen.Screen,
    card: c_int,
    im_func: InputMethodFunc,
    im_data: c.gpointer,
};

pub const Display = extern struct {
    parent: c.WPEDisplay,
    state: DisplayState,
};

const Class = extern struct {
    parent: c.WPEDisplayClass,
};

pub const InputMethodFunc = ?*const fn (?*c.WPEDisplay, ?*c.WPEView, c.gpointer) callconv(.c) ?*c.WPEInputMethodContext;

const Format = extern struct {
    fourcc: u32,
    modifier: u64,
};

var parent_class: ?*c.GObjectClass = null;
var once: g.Once = .{};

pub fn getType() c.GType {
    return once.get(make);
}

fn make() c.GType {
    return g.register(c.wpe_display_get_type(), "FotoneDisplay", Class, Display, classInit, instanceInit);
}

fn of(p: anytype) *Display {
    return @ptrCast(@alignCast(p));
}

fn instanceInit(inst: [*c]c.GTypeInstance, _: c.gpointer) callconv(.c) void {
    const d = of(inst);
    fotone_platform_display_init(&d.state);
}

fn finalize(o: [*c]c.GObject) callconv(.c) void {
    const d = of(o);
    fotone_platform_display_release(&d.state);
    parent_class.?.finalize.?(o);
}

fn connect(display: [*c]c.WPEDisplay, _: [*c][*c]c.GError) callconv(.c) c.gboolean {
    var devices: [64]c.drmDevicePtr = undefined;
    return fotone_platform_display_connect(&of(display).state, &devices, devices.len);
}

fn createView(display: [*c]c.WPEDisplay) callconv(.c) [*c]c.WPEView {
    return @ptrCast(@alignCast(c.g_object_new(view.getType(), "display", display, @as(?*anyopaque, null))));
}

fn createToplevel(display: [*c]c.WPEDisplay, _: c.guint) callconv(.c) [*c]c.WPEToplevel {
    return @ptrCast(@alignCast(c.g_object_new(toplevel.getType(), "display", display, @as(?*anyopaque, null))));
}

fn getEglDisplay(display: [*c]c.WPEDisplay, err: [*c][*c]c.GError) callconv(.c) c.gpointer {
    return fotone_platform_display_egl(&of(display).state, err);
}

fn getDrmDevice(display: [*c]c.WPEDisplay) callconv(.c) ?*c.WPEDRMDevice {
    return of(display).state.drm;
}

fn getKeymap(display: [*c]c.WPEDisplay) callconv(.c) ?*c.WPEKeymap {
    const d = of(display);
    return fotone_platform_display_keymap(&d.state);
}

fn getPreferredFormats(display: [*c]c.WPEDisplay) callconv(.c) ?*c.WPEBufferFormats {
    const d = of(display);
    return fotone_platform_display_formats(&d.state);
}

fn nScreens(_: [*c]c.WPEDisplay) callconv(.c) c.guint {
    return 1;
}

fn getScreen(display: [*c]c.WPEDisplay, index: c.guint) callconv(.c) [*c]c.WPEScreen {
    const s = of(display).state.screen orelse return null;
    return if (index == 0) &s.parent else null;
}

pub fn screenOf(display: ?*c.WPEDisplay) ?*screen.Screen {
    return of(display orelse return null).state.screen;
}

fn createInputMethodContext(display: [*c]c.WPEDisplay, v: [*c]c.WPEView) callconv(.c) [*c]c.WPEInputMethodContext {
    return fotone_platform_input_method(&of(display).state, display, v);
}

pub export fn fotone_display_set_input_method_func(display: [*c]c.WPEDisplay, func: InputMethodFunc, data: c.gpointer) void {
    fotone_platform_set_input_method(&of(display).state, func, data);
}

fn classInit(klass: c.gpointer, _: c.gpointer) callconv(.c) void {
    parent_class = @ptrCast(@alignCast(c.g_type_class_peek_parent(klass)));
    g.objectClass(klass).finalize = finalize;
    const dc: *c.WPEDisplayClass = @ptrCast(@alignCast(klass));
    dc.connect = connect;
    dc.create_view = createView;
    dc.create_toplevel = createToplevel;
    dc.create_input_method_context = createInputMethodContext;
    dc.get_egl_display = getEglDisplay;
    dc.get_drm_device = getDrmDevice;
    dc.get_keymap = getKeymap;
    dc.get_preferred_buffer_formats = getPreferredFormats;
    dc.get_n_screens = nScreens;
    dc.get_screen = getScreen;
}

extern fn fotone_platform_input_method(*DisplayState, [*c]c.WPEDisplay, [*c]c.WPEView) [*c]c.WPEInputMethodContext;
extern fn fotone_platform_set_input_method(*DisplayState, InputMethodFunc, c.gpointer) void;

fn callInputMethod(func: InputMethodFunc, display: [*c]c.WPEDisplay, v: [*c]c.WPEView, data: c.gpointer) callconv(.c) ?*c.WPEInputMethodContext {
    return func.?(display, v, data);
}

extern fn fotone_platform_display_connect(*DisplayState, [*]c.drmDevicePtr, c_int) c.gboolean;
extern fn fotone_platform_display_egl(*DisplayState, [*c][*c]c.GError) c.gpointer;
extern fn fotone_platform_display_init(*DisplayState) void;
extern fn fotone_platform_display_release(*DisplayState) void;
extern fn fotone_platform_display_keymap(*DisplayState) ?*c.WPEKeymap;
extern fn fotone_platform_display_formats(*DisplayState) ?*c.WPEBufferFormats;
extern fn fotone_platform_display_set_node(*DisplayState, [*c]const u8) void;
extern fn fotone_platform_display_add_format(*DisplayState, u32, u64) void;
extern fn fotone_platform_display_set_screen(*DisplayState, c_int, c_int, f64) void;
extern fn fotone_platform_display_set_output(*DisplayState, [*c]const u8, c_int) void;

fn openDisplayNode(node: [*c]const u8) callconv(.c) c_int {
    return c.open(node, c.O_RDWR | c.O_CLOEXEC);
}

fn eglPlatformDisplay(platform: c.EGLenum, native: c.gpointer) callconv(.c) c.gpointer {
    return c.eglGetPlatformDisplayEXT(platform, native, null);
}

fn newScreen() callconv(.c) *screen.Screen {
    return screen.new(1);
}

fn screenRate(s: *screen.Screen, refresh: c_int) callconv(.c) void {
    screen.setRate(s, refresh);
}

fn screenVBlank(s: *screen.Screen, fd: c_int, crtc: c_int) callconv(.c) void {
    screen.setVBlank(s, fd, crtc);
}

comptime {
    std.debug.assert(c.WPE_BUFFER_FORMAT_USAGE_RENDERING == 0);
    std.debug.assert(@sizeOf(Format) == 16);
    std.debug.assert(@offsetOf(Format, "modifier") == 8);
    std.debug.assert(@offsetOf(c.GArray, "len") == 8);
    std.debug.assert(@sizeOf(DisplayState) == 80);
    std.debug.assert(@offsetOf(DisplayState, "formats") == 32);
    std.debug.assert(@offsetOf(DisplayState, "screen") == 48);
    std.debug.assert(@offsetOf(DisplayState, "card") == 56);
    std.debug.assert(@offsetOf(c.drmModeRes, "count_crtcs") == 16);
    std.debug.assert(@offsetOf(c.drmModeRes, "crtcs") == 24);
    std.debug.assert(@offsetOf(c.drmModeRes, "count_connectors") == 32);
    std.debug.assert(@offsetOf(c.drmModeRes, "connectors") == 40);
    std.debug.assert(@offsetOf(c.drmModeConnector, "encoder_id") == 4);
    std.debug.assert(@offsetOf(c.drmModeConnector, "connector_type") == 8);
    std.debug.assert(@offsetOf(c.drmModeConnector, "connector_type_id") == 12);
    std.debug.assert(@offsetOf(c.drmModeEncoder, "crtc_id") == 8);
    std.debug.assert(c.DRM_NODE_PRIMARY == 0 and c.DRM_NODE_RENDER == 2);
    std.debug.assert(@offsetOf(c.drmDevice, "nodes") == 0);
    std.debug.assert(@offsetOf(c.drmDevice, "available_nodes") == 8);
    std.debug.assert(c.EGL_PLATFORM_GBM_KHR == 0x31d7);
    std.debug.assert(c.EGL_PLATFORM_SURFACELESS_MESA == 0x31dd);
    std.debug.assert(c.WPE_EGL_ERROR_NOT_AVAILABLE == 0);
    std.debug.assert(@offsetOf(DisplayState, "im_func") == 64);
    @export(&callInputMethod, .{ .name = "fotone_platform_call_input_method", .visibility = .hidden });
    @export(&openDisplayNode, .{ .name = "fotone_platform_open_node", .visibility = .hidden });
    @export(&eglPlatformDisplay, .{ .name = "fotone_platform_egl_display", .visibility = .hidden });
    @export(&newScreen, .{ .name = "fotone_platform_new_screen", .visibility = .hidden });
    @export(&screenRate, .{ .name = "fotone_platform_screen_rate", .visibility = .hidden });
    @export(&screenVBlank, .{ .name = "fotone_platform_screen_vblank", .visibility = .hidden });
}

pub export fn fotone_display_get_type() c.GType {
    return getType();
}

pub export fn fotone_display_new(render_node: [*c]const u8) [*c]c.WPEDisplay {
    const o: *Display = @ptrCast(@alignCast(c.g_object_new(getType(), null)));
    fotone_platform_display_set_node(&o.state, render_node);
    return &o.parent;
}

pub export fn fotone_display_add_format(display: [*c]c.WPEDisplay, fourcc: u32, modifier: u64) void {
    fotone_platform_display_add_format(&of(display).state, fourcc, modifier);
}

pub export fn fotone_display_set_screen(display: [*c]c.WPEDisplay, width: c_int, height: c_int, scale: f64) void {
    fotone_platform_display_set_screen(&of(display).state, width, height, scale);
}

pub export fn fotone_display_set_output(display: [*c]c.WPEDisplay, connector: [*c]const u8, refresh: c_int) void {
    const d = of(display);
    fotone_platform_display_set_output(&d.state, connector, refresh);
}

pub export fn fotone_display_get_render_node(display: [*c]c.WPEDisplay) [*c]const u8 {
    return of(display).state.node;
}

test "display keeps the formats the host offers" {
    const d = fotone_display_new(null);
    defer c.g_object_unref(d);
    fotone_display_add_format(d, 0x34325258, 0);
    fotone_display_add_format(d, 0x34325241, 0x00ffffffffffffff);
    try std.testing.expectEqual(@as(c.guint, 2), of(d).state.formats.*.len);
}

test "display offers one screen at the monitor rate" {
    const d = fotone_display_new(null);
    defer c.g_object_unref(d);
    try std.testing.expectEqual(@as(c.guint, 1), c.wpe_display_get_n_screens(d));
    fotone_display_set_screen(d, 1920, 1200, 1.25);
    fotone_display_set_output(d, null, 120000);
    const s = c.wpe_display_get_screen(d, 0);
    try std.testing.expectEqual(@as(c_int, 120000), c.wpe_screen_get_refresh_rate(s));
    try std.testing.expectEqual(@as(c_int, 1920), c.wpe_screen_get_width(s));
    try std.testing.expect(c.wpe_screen_get_sync_observer(s) != null);
}
