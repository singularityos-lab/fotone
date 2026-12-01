const std = @import("std");
const c = @import("c.zig").c;
const ui = @import("ui.zig");
const webapp = @import("webapp.zig");
const print = @import("print.zig");
const devtools = @import("devtools.zig");
extern fn fotone_webview_identify_audio() void;
const passwords = @import("passwords.zig");
const dnr = @import("dnr.zig");
const widevine = @import("widevine.zig");
const sites = @import("sites.zig");
const files = @import("files.zig");
const authn = @import("authn.zig");
const pagetr = @import("translate.zig");
extern fn fotone_desktop_apply_material(*c.GtkWidget, [*c]const u8) bool;
const material_query = "(document.querySelector('meta[name=\"sinty-material\"]') || {}).content || ''";
const extensions = @import("extensions.zig");
const im = @import("im.zig");

comptime {
    _ = authn;
    _ = pagetr;
    _ = material;
}

pub const WebView = extern struct {
    parent: c.GtkWidget,
    web: ?*c.WebKitWebView,
    view: ?*c.WPEView,
    toplevel: ?*c.WPEToplevel,
    texture: ?*c.GdkTexture,
    clock: ?*c.GdkFrameClock,
    paint: c.gulong,
    fresh: c.gboolean,
    pinch_base: f64,
    swipe_dx: f64,
    hidden_at: i64,
    state: ?*c.WebKitWebViewSessionState,
    holding: c.gboolean,
    last_x: f64,
    last_y: f64,
    fs_window: ?*c.GtkWindow,
    transparent: c.gboolean,
    passwords: c.gboolean,
    surface: ?*c.GdkSurface,
    rescale: c.gulong,
    restate: c.gulong,
    nudge: c.guint,
    frozen: c.gboolean,
    asking: c.gboolean,
};

extern fn webkit_fotone_web_view_set_suspended(web: ?*c.WebKitWebView, suspended: c.gboolean) void;

const Class = extern struct {
    parent: c.GtkWidgetClass,
};

var parent_class: ?*c.GtkWidgetClass = null;
var type_id: c.GType = 0;
var shared: ?*c.WPEDisplay = null;
var views: ?*c.GPtrArray = null;
var watch: c.guint = 0;

fn of(p: anytype) *WebView {
    return @ptrCast(@alignCast(p));
}

fn widget(w: *WebView) *c.GtkWidget {
    return &w.parent;
}

pub fn getType() c.GType {
    if (c.g_once_init_enter_pointer(@ptrCast(&type_id)) != 0) {
        const t = c.g_type_register_static_simple(c.gtk_widget_get_type(), c.g_intern_static_string("SitWebView"), @sizeOf(Class), classInit, @sizeOf(WebView), instanceInit, 0);
        c.fotone_gtk_accessible_implement(t);
        c.g_once_init_leave_pointer(@ptrCast(&type_id), @ptrFromInt(t));
    }
    return type_id;
}

fn display() ?*c.WPEDisplay {
    if (shared) |d| return d;
    const d = c.fotone_display_new(null);
    if (c.gdk_display_get_default()) |gd| {
        const formats = c.gdk_display_get_dmabuf_formats(gd);
        var i: usize = 0;
        while (i < c.gdk_dmabuf_formats_get_n_formats(formats)) : (i += 1) {
            var fourcc: u32 = 0;
            var modifier: u64 = 0;
            c.gdk_dmabuf_formats_get_format(formats, i, &fourcc, &modifier);
            c.fotone_display_add_format(d, fourcc, modifier);
        }
    }
    c.fotone_display_set_input_method_func(d, createInputMethod, null);
    devtools.prepare();
    fotone_webview_identify_audio();
    c.fotone_webview_warm_scripts();
    var err: [*c]c.GError = null;
    if (c.wpe_display_connect(d, &err) == 0) {
        std.log.warn("fotone display: {s}", .{if (err) |e| std.mem.span(e.*.message) else "unknown error"});
        c.g_clear_error(&err);
    }
    followSettings(d);
    c.fotone_portal_accent_follow(d, setAccent);
    shared = d;
    return d;
}

fn syncSettings(gs: ?*anyopaque, _: ?*anyopaque, data: ?*anyopaque) callconv(.c) void {
    const d: *c.WPEDisplay = @ptrCast(@alignCast(data orelse return));
    const s = c.wpe_display_get_settings(d) orelse return;
    const src = c.WPE_SETTINGS_SOURCE_PLATFORM;
    var prefs: c.FotonePreferences = undefined;
    const font = c.fotone_gtk_read_settings(gs, &prefs);
    defer c.g_free(font);
    if (font != null) _ = c.wpe_settings_set_string(s, c.WPE_SETTING_FONT_NAME, font, src, null);
    _ = c.wpe_settings_set_boolean(s, c.WPE_SETTING_DARK_MODE, prefs.dark, src, null);
    _ = c.wpe_settings_set_boolean(s, c.WPE_SETTING_REDUCED_MOTION, prefs.reduced_motion, src, null);
    _ = c.wpe_settings_set_boolean(s, c.WPE_SETTING_FONT_ANTIALIAS, prefs.antialias, src, null);
    _ = c.wpe_settings_set_byte(s, c.WPE_SETTING_FONT_HINTING_STYLE, prefs.hint, src, null);
    _ = c.wpe_settings_set_byte(s, c.WPE_SETTING_FONT_SUBPIXEL_LAYOUT, prefs.subpixel, src, null);
    if (prefs.dpi > 0) _ = c.wpe_settings_set_double(s, c.WPE_SETTING_FONT_DPI, prefs.dpi, src, null);
    _ = c.wpe_settings_set_uint32(s, c.WPE_SETTING_CURSOR_BLINK_TIME, prefs.blink_time, src, null);
    _ = c.wpe_settings_set_uint32(s, c.WPE_SETTING_DOUBLE_CLICK_TIME, prefs.click_time, src, null);
    _ = c.wpe_settings_set_uint32(s, c.WPE_SETTING_DOUBLE_CLICK_DISTANCE, prefs.click_distance, src, null);
    _ = c.wpe_settings_set_uint32(s, c.WPE_SETTING_DRAG_THRESHOLD, prefs.drag_threshold, src, null);
    _ = c.wpe_settings_set_boolean(s, c.WPE_SETTING_OVERLAY_SCROLLBARS, prefs.overlay, src, null);
}

fn followSettings(d: *c.WPEDisplay) void {
    const gs = c.gtk_settings_get_default() orelse return;
    _ = c.wpe_settings_set_boolean(c.wpe_display_get_settings(d), c.WPE_SETTING_CREATE_VIEWS_WITH_A_TOPLEVEL, 0, c.WPE_SETTINGS_SOURCE_PLATFORM, null);
    syncSettings(gs, null, d);
    c.fotone_gtk_follow_settings(gs, d, syncSettings);
}

fn enableFeatures(st: *c.WebKitSettings) void {
    const list = c.webkit_settings_get_all_features() orelse return;
    defer c.webkit_feature_list_unref(list);
    var i: usize = 0;
    while (i < c.webkit_feature_list_get_length(list)) : (i += 1) {
        const f = c.webkit_feature_list_get(list, i);
        const id = c.webkit_feature_get_identifier(f) orelse continue;
        if (c.fotone_gtk_enable_feature(id)) c.webkit_settings_set_feature_enabled(st, f, 1);
    }
}

fn setAccent(data: ?*anyopaque, color: [*c]const u8) callconv(.c) void {
    const d: *c.WPEDisplay = @ptrCast(@alignCast(data orelse return));
    _ = c.wpe_settings_set_string(c.wpe_display_get_settings(d), c.WPE_SETTING_ACCENT_COLOR, color, c.WPE_SETTINGS_SOURCE_PLATFORM, null);
}

fn createInputMethod(_: ?*c.WPEDisplay, view: ?*c.WPEView, _: c.gpointer) callconv(.c) ?*c.WPEInputMethodContext {
    const ctx = im.create(view);
    if (view) |v| {
        if (c.g_object_get_data(@ptrCast(v), "sit-widget")) |wd| im.bind(ctx, @ptrCast(@alignCast(wd)));
    }
    return ctx;
}

fn releaseBuffer(data: c.gpointer) callconv(.c) void {
    c.g_object_unref(data);
}

fn dmabufTexture(w: *WebView, buffer: *c.WPEBuffer) ?*c.GdkTexture {
    const d: *c.WPEBufferDMABuf = @ptrCast(buffer);
    const b = c.gdk_dmabuf_texture_builder_new();
    defer c.g_object_unref(b);
    c.gdk_dmabuf_texture_builder_set_display(b, c.gtk_widget_get_display(widget(w)));
    c.gdk_dmabuf_texture_builder_set_width(b, @intCast(c.wpe_buffer_get_width(buffer)));
    c.gdk_dmabuf_texture_builder_set_height(b, @intCast(c.wpe_buffer_get_height(buffer)));
    c.gdk_dmabuf_texture_builder_set_fourcc(b, c.wpe_buffer_dma_buf_get_format(d));
    c.gdk_dmabuf_texture_builder_set_modifier(b, c.wpe_buffer_dma_buf_get_modifier(d));
    const n = c.wpe_buffer_dma_buf_get_n_planes(d);
    c.gdk_dmabuf_texture_builder_set_n_planes(b, n);
    var i: c.guint = 0;
    while (i < n) : (i += 1) {
        c.gdk_dmabuf_texture_builder_set_fd(b, i, c.wpe_buffer_dma_buf_get_fd(d, i));
        c.gdk_dmabuf_texture_builder_set_stride(b, i, c.wpe_buffer_dma_buf_get_stride(d, i));
        c.gdk_dmabuf_texture_builder_set_offset(b, i, c.wpe_buffer_dma_buf_get_offset(d, i));
    }
    const region = damageOf(w, buffer);
    defer if (region) |r| c.cairo_region_destroy(r);
    if (region) |r| {
        c.gdk_dmabuf_texture_builder_set_update_texture(b, w.texture);
        c.gdk_dmabuf_texture_builder_set_update_region(b, r);
    }
    var err: [*c]c.GError = null;
    const t = c.gdk_dmabuf_texture_builder_build(b, releaseBuffer, c.g_object_ref(buffer), &err);
    if (t == null) {
        std.log.warn("fotone dmabuf: {s}", .{if (err) |e| std.mem.span(e.*.message) else "unknown error"});
        c.g_clear_error(&err);
        c.g_object_unref(buffer);
    }
    return t;
}

fn damageOf(w: *WebView, buffer: *c.WPEBuffer) ?*c.cairo_region_t {
    const old = w.texture orelse return null;
    if (c.gdk_texture_get_width(old) != c.wpe_buffer_get_width(buffer) or c.gdk_texture_get_height(old) != c.wpe_buffer_get_height(buffer)) return null;
    const v = w.view orelse return null;
    var n: c.guint = 0;
    const rects = c.fotone_view_get_damage(v, &n);
    if (n == 0) return null;
    const region = c.cairo_region_create();
    for (rects[0..n]) |r| {
        const cr: c.cairo_rectangle_int_t = .{ .x = r.x, .y = r.y, .width = r.width, .height = r.height };
        _ = c.cairo_region_union_rectangle(region, &cr);
    }
    return region;
}

fn shmTexture(w: *WebView, buffer: *c.WPEBuffer) ?*c.GdkTexture {
    const s: *c.WPEBufferSHM = @ptrCast(buffer);
    if (c.wpe_buffer_shm_get_format(s) != c.WPE_PIXEL_FORMAT_ARGB8888) return null;
    const src = c.wpe_buffer_shm_get_data(s) orelse return null;
    var size: usize = 0;
    const data = c.g_bytes_get_data(src, &size);
    const copy = c.g_bytes_new(data, size);
    defer c.g_bytes_unref(copy);
    const b = c.gdk_memory_texture_builder_new();
    defer c.g_object_unref(b);
    c.gdk_memory_texture_builder_set_width(b, c.wpe_buffer_get_width(buffer));
    c.gdk_memory_texture_builder_set_height(b, c.wpe_buffer_get_height(buffer));
    c.gdk_memory_texture_builder_set_format(b, c.GDK_MEMORY_B8G8R8A8_PREMULTIPLIED);
    c.gdk_memory_texture_builder_set_bytes(b, copy);
    c.gdk_memory_texture_builder_set_stride(b, c.wpe_buffer_shm_get_stride(s));
    const region = damageOf(w, buffer);
    defer if (region) |r| c.cairo_region_destroy(r);
    if (region) |r| {
        c.gdk_memory_texture_builder_set_update_texture(b, w.texture);
        c.gdk_memory_texture_builder_set_update_region(b, r);
    }
    return c.gdk_memory_texture_builder_build(b);
}

fn isA(o: anytype, t: c.GType) bool {
    return c.g_type_check_instance_is_a(@ptrCast(@alignCast(o)), t) != 0;
}

fn frame(view: ?*c.WPEView, buffer: ?*c.WPEBuffer, data: c.gpointer) callconv(.c) void {
    const w = of(data);
    const b = buffer orelse return;
    if (w.holding != 0) {
        c.fotone_view_frame_presented(view);
        return;
    }
    const t = if (isA(b, c.wpe_buffer_dma_buf_get_type())) dmabufTexture(w, b) else if (isA(b, c.wpe_buffer_shm_get_type())) shmTexture(w, b) else null;
    if (t == null) {
        c.fotone_view_frame_presented(view);
        return;
    }
    if (w.texture) |old| c.g_object_unref(old);
    w.texture = t;
    w.fresh = 1;
    c.gtk_widget_queue_draw(widget(w));
    if (w.nudge == 0) w.nudge = c.g_timeout_add(late_present_ms, presentLate, w);
}

const late_present_ms = 100;

fn presentLate(data: c.gpointer) callconv(.c) c.gboolean {
    const w = of(data);
    w.nudge = 0;
    if (w.fresh != 0) {
        w.fresh = 0;
        if (w.view) |v| c.fotone_view_frame_presented(v);
    }
    return 0;
}

fn cancelNudge(w: *WebView) void {
    if (w.nudge != 0) _ = c.g_source_remove(w.nudge);
    w.nudge = 0;
}

fn cursorChanged(_: ?*c.WPEView, name: [*c]const u8, bytes: ?*c.GBytes, width: c.guint, height: c.guint, stride: c.guint, x: c.guint, y: c.guint, data: c.gpointer) callconv(.c) void {
    const wd = widget(of(data));
    if (name != null) {
        c.gtk_widget_set_cursor_from_name(wd, if (std.mem.eql(u8, std.mem.span(name), "default")) null else name);
        return;
    }
    const b = bytes orelse return;
    const builder = c.gdk_memory_texture_builder_new();
    defer c.g_object_unref(builder);
    c.gdk_memory_texture_builder_set_width(builder, @intCast(width));
    c.gdk_memory_texture_builder_set_height(builder, @intCast(height));
    c.gdk_memory_texture_builder_set_format(builder, c.GDK_MEMORY_B8G8R8A8_PREMULTIPLIED);
    c.gdk_memory_texture_builder_set_bytes(builder, b);
    c.gdk_memory_texture_builder_set_stride(builder, stride);
    const t = c.gdk_memory_texture_builder_build(builder) orelse return;
    defer c.g_object_unref(t);
    const cursor = c.gdk_cursor_new_from_texture(t, @intCast(x), @intCast(y), null);
    defer c.g_object_unref(cursor);
    c.gtk_widget_set_cursor(wd, cursor);
}

fn afterPaint(_: ?*c.GdkFrameClock, data: c.gpointer) callconv(.c) void {
    const w = of(data);
    if (w.fresh == 0) return;
    w.fresh = 0;
    cancelNudge(w);
    if (w.view) |v| c.fotone_view_frame_presented(v);
}

fn snapshot(wd: [*c]c.GtkWidget, s: ?*c.GtkSnapshot) callconv(.c) void {
    const w = of(wd);
    const t = w.texture orelse return;
    const r: c.graphene_rect_t = .{
        .origin = .{ .x = 0, .y = 0 },
        .size = .{ .width = @floatFromInt(c.gtk_widget_get_width(wd)), .height = @floatFromInt(c.gtk_widget_get_height(wd)) },
    };
    c.gtk_snapshot_append_texture(s, t, &r);
}

fn scaleOf(wd: [*c]c.GtkWidget) f64 {
    if (c.gtk_widget_get_native(wd)) |n| {
        if (c.gtk_native_get_surface(n)) |s| return c.gdk_surface_get_scale(s);
    }
    return @floatFromInt(c.gtk_widget_get_scale_factor(wd));
}

fn sizeAllocate(wd: [*c]c.GtkWidget, width: c_int, height: c_int, _: c_int) callconv(.c) void {
    const w = of(wd);
    if (w.toplevel) |t| c.fotone_toplevel_configure(t, width, height, scaleOf(wd));
}

fn scaleChanged(_: ?*c.GObject, _: ?*c.GParamSpec, data: c.gpointer) callconv(.c) void {
    const w = of(data);
    const wd = widget(w);
    if (w.toplevel) |t| c.fotone_toplevel_configure(t, c.gtk_widget_get_width(wd), c.gtk_widget_get_height(wd), scaleOf(wd));
    followMonitor(w);
}

fn stateChanged(_: ?*c.GObject, _: ?*c.GParamSpec, data: c.gpointer) callconv(.c) void {
    const w = of(data);
    const sf = w.surface orelse return;
    const v = w.view orelse return;
    if (!isA(sf, c.gdk_toplevel_get_type())) return;
    const suspended = (c.gdk_toplevel_get_state(@ptrCast(sf)) & c.GDK_TOPLEVEL_STATE_SUSPENDED) != 0;
    c.wpe_view_set_visible(v, @intFromBool(!suspended));
}

fn sleep(w: *WebView) void {
    const web = w.web orelse return;
    if (w.state != null or w.texture == null) return;
    w.state = c.webkit_web_view_get_session_state(web);
    w.holding = 1;
    c.webkit_web_view_load_uri(web, "about:blank");
}

fn wake(w: *WebView) void {
    const web = w.web orelse return;
    const state = w.state orelse return;
    w.state = null;
    c.webkit_web_view_restore_session_state(web, state);
    c.webkit_web_view_session_state_unref(state);
    const item = c.webkit_back_forward_list_get_current_item(c.webkit_web_view_get_back_forward_list(web));
    if (item != null) c.webkit_web_view_go_to_back_forward_list_item(web, item) else w.holding = 0;
}

fn materialRead(src: [*c]c.GObject, res: ?*c.GAsyncResult, data: c.gpointer) callconv(.c) void {
    const v = c.webkit_web_view_evaluate_javascript_finish(@ptrCast(@alignCast(src)), res, null) orelse return;
    defer c.g_object_unref(v);
    const text = c.jsc_value_to_string(v);
    defer c.g_free(text);
    if (text == null) return;
    const w = of(data);
    if (fotone_desktop_apply_material(widget(w), text)) sit_web_view_set_transparent(w, 1);
}

fn loadChanged(web: ?*c.WebKitWebView, event: c.WebKitLoadEvent, data: c.gpointer) callconv(.c) void {
    const w = of(data);
    if (event == c.WEBKIT_LOAD_COMMITTED and w.state == null) w.holding = 0;
    if (event != c.WEBKIT_LOAD_FINISHED) return;
    if (c.fotone_permission_app(web) != null and w.transparent == 0) c.webkit_web_view_evaluate_javascript(web, material_query, -1, null, null, null, materialRead, w);
    if (w.passwords != 0) passwords.fill(web orelse return);
}

fn submitForm(web: ?*c.WebKitWebView, req: ?*c.WebKitFormSubmissionRequest, data: c.gpointer) callconv(.c) void {
    const w = of(data);
    if (w.passwords == 0) return;
    passwords.submitted(web orelse return, req orelse return, ui.windowOf(widget(w)));
}

fn busy(w: *WebView) bool {
    const web = w.web orelse return true;
    if (c.fotone_permission_app(web) != null) return true;
    if (c.webkit_web_view_is_playing_audio(web) != 0) return true;
    if (c.webkit_web_view_get_camera_capture_state(web) != c.WEBKIT_MEDIA_CAPTURE_STATE_NONE) return true;
    if (c.webkit_web_view_get_microphone_capture_state(web) != c.WEBKIT_MEDIA_CAPTURE_STATE_NONE) return true;
    return c.webkit_web_view_get_display_capture_state(web) != c.WEBKIT_MEDIA_CAPTURE_STATE_NONE;
}

fn freezeRead(src: [*c]c.GObject, res: ?*c.GAsyncResult, data: c.gpointer) callconv(.c) void {
    const w = of(data);
    w.asking = 0;
    defer c.g_object_unref(w);
    const v = c.webkit_web_view_evaluate_javascript_finish(@ptrCast(@alignCast(src)), res, null) orelse return;
    defer c.g_object_unref(v);
    const text = c.jsc_value_to_string(v);
    defer c.g_free(text);
    if (text != null and std.mem.eql(u8, std.mem.span(text), "granted")) return;
    if (w.hidden_at == 0 or busy(w)) return;
    w.frozen = 1;
    webkit_fotone_web_view_set_suspended(w.web, 1);
}

fn freeze(w: *WebView) void {
    if (w.frozen != 0 or w.asking != 0 or w.state != null) return;
    w.asking = 1;
    _ = c.g_object_ref(w);
    c.webkit_web_view_evaluate_javascript(w.web, "typeof Notification === 'undefined' ? 'none' : Notification.permission", -1, null, null, null, freezeRead, w);
}

fn thaw(w: *WebView) void {
    if (w.frozen == 0) return;
    w.frozen = 0;
    webkit_fotone_web_view_set_suspended(w.web, 0);
}

extern fn fotone_webview_pressure() f64;
extern fn fotone_webview_budget() usize;
extern fn fotone_webview_memory_budget() u64;
extern fn fotone_webview_memory_used() u64;
extern fn fotone_webview_should_sleep(i64, f64) bool;
extern fn fotone_webview_site_limit(f64) usize;
extern fn fotone_webview_should_freeze(i64, bool) bool;

fn check(_: c.gpointer) callconv(.c) c.gboolean {
    const list = views orelse return 1;
    const now = c.g_get_monotonic_time();
    const p = fotone_webview_pressure();
    var awake: usize = 0;
    var i: c.guint = 0;
    while (i < list.*.len) : (i += 1) {
        const w = of(list.*.pdata[i]);
        if (w.hidden_at > 0 and fotone_webview_should_sleep(now - w.hidden_at, p)) {
            thaw(w);
            sleep(w);
        } else if (w.hidden_at > 0 and fotone_webview_should_freeze(now - w.hidden_at, busy(w))) freeze(w);
        if (w.state == null) awake += 1;
    }
    const limit = fotone_webview_budget();
    while (awake > limit) : (awake -= 1) {
        const oldest = oldestHidden(list) orelse break;
        thaw(oldest);
        sleep(oldest);
        if (oldest.state == null) break;
    }
    limitSites(list, fotone_webview_site_limit(p));
    if (fotone_webview_memory_used() > fotone_webview_memory_budget()) {
        if (heaviestSiteOldest(list)) |w| {
            thaw(w);
            sleep(w);
        }
    }
    return 1;
}

fn sleepable(w: *WebView) bool {
    return w.hidden_at > 0 and w.state == null and w.texture != null and !busy(w);
}

fn heaviestSiteOldest(list: *c.GPtrArray) ?*WebView {
    var best: ?*WebView = null;
    var best_count: usize = 0;
    var i: c.guint = 0;
    while (i < list.*.len) : (i += 1) {
        const candidate = of(list.*.pdata[i]);
        if (!sleepable(candidate)) continue;
        const site = siteOf(candidate) orelse continue;
        defer c.g_free(site);
        var count: usize = 0;
        var oldest = candidate;
        var j: c.guint = 0;
        while (j < list.*.len) : (j += 1) {
            const w = of(list.*.pdata[j]);
            if (!sleepable(w)) continue;
            const other = siteOf(w) orelse continue;
            defer c.g_free(other);
            if (c.g_strcmp0(site, other) != 0) continue;
            count += 1;
            if (w.hidden_at < oldest.hidden_at) oldest = w;
        }
        if (count > best_count or count == best_count and best != null and oldest.hidden_at < best.?.hidden_at) {
            best = oldest;
            best_count = count;
        }
    }
    return best;
}

fn siteOf(w: *WebView) ?[*:0]u8 {
    const web = w.web orelse return null;
    const uri = c.webkit_web_view_get_uri(web) orelse return null;
    const parsed = c.g_uri_parse(uri, c.G_URI_FLAGS_NONE, null) orelse return null;
    defer c.g_uri_unref(parsed);
    const host = c.g_uri_get_host(parsed) orelse return null;
    const base = c.soup_tld_get_base_domain(host, null);
    return c.g_strdup(if (base != null) base else host);
}

fn limitSites(list: *c.GPtrArray, limit: usize) void {
    var i: c.guint = 0;
    while (i < list.*.len) : (i += 1) {
        const site = siteOf(of(list.*.pdata[i])) orelse continue;
        defer c.g_free(site);
        while (true) {
            var count: usize = 0;
            var oldest: ?*WebView = null;
            var j: c.guint = 0;
            while (j < list.*.len) : (j += 1) {
                const w = of(list.*.pdata[j]);
                if (w.hidden_at == 0 or w.state != null or w.texture == null or busy(w)) continue;
                const other = siteOf(w) orelse continue;
                defer c.g_free(other);
                if (c.g_strcmp0(site, other) != 0) continue;
                count += 1;
                if (oldest == null or w.hidden_at < oldest.?.hidden_at) oldest = w;
            }
            if (count <= limit) break;
            const w = oldest orelse break;
            thaw(w);
            sleep(w);
            if (w.state == null) break;
        }
    }
}

fn oldestHidden(list: *c.GPtrArray) ?*WebView {
    var best: ?*WebView = null;
    var i: c.guint = 0;
    while (i < list.*.len) : (i += 1) {
        const w = of(list.*.pdata[i]);
        if (w.hidden_at == 0 or w.state != null or w.texture == null) continue;
        if (best == null or w.hidden_at < best.?.hidden_at) best = w;
    }
    return best;
}

fn followMonitor(w: *WebView) void {
    const sf = w.surface orelse return;
    const d = shared orelse return;
    const m = c.gdk_display_get_monitor_at_surface(c.gdk_surface_get_display(sf), sf) orelse return;
    var geo: c.GdkRectangle = undefined;
    c.gdk_monitor_get_geometry(m, &geo);
    c.fotone_display_set_screen(d, geo.width, geo.height, c.gdk_monitor_get_scale(m));
    c.fotone_display_set_output(d, c.gdk_monitor_get_connector(m), c.gdk_monitor_get_refresh_rate(m));
}

fn track(w: *WebView) void {
    if (views == null) views = c.g_ptr_array_new();
    c.g_ptr_array_add(views, w);
    if (watch == 0) watch = c.g_timeout_add_seconds(10, check, null);
}

fn map(wd: [*c]c.GtkWidget) callconv(.c) void {
    parent_class.?.map.?(wd);
    const w = of(wd);
    w.hidden_at = 0;
    thaw(w);
    wake(w);
    w.clock = c.gtk_widget_get_frame_clock(wd);
    if (w.clock) |k| w.paint = c.g_signal_connect_data(k, "after-paint", @ptrCast(&afterPaint), w, null, 0);
    if (c.gtk_widget_get_native(wd)) |n| w.surface = c.gtk_native_get_surface(n);
    followMonitor(w);
    if (w.surface) |sf| w.rescale = c.g_signal_connect_data(sf, "notify::scale", @ptrCast(&scaleChanged), w, null, 0);
    if (w.surface) |sf| w.restate = c.g_signal_connect_data(sf, "notify::state", @ptrCast(&stateChanged), w, null, 0);
    if (w.view) |v| c.wpe_view_set_toplevel(v, w.toplevel);
    stateChanged(null, null, w);
}

fn unmap(wd: [*c]c.GtkWidget) callconv(.c) void {
    const w = of(wd);
    if (w.view) |v| c.wpe_view_set_toplevel(v, null);
    if (w.clock) |k| c.g_signal_handler_disconnect(k, w.paint);
    w.clock = null;
    w.paint = 0;
    if (w.surface) |sf| c.g_signal_handler_disconnect(sf, w.rescale);
    if (w.surface) |sf| c.g_signal_handler_disconnect(sf, w.restate);
    w.surface = null;
    w.rescale = 0;
    w.restate = 0;
    w.hidden_at = c.g_get_monotonic_time();
    parent_class.?.unmap.?(wd);
}

fn modifiers(state: c.GdkModifierType) c.WPEModifiers {
    const pairs = [_][2]c_uint{
        .{ c.GDK_CONTROL_MASK, c.WPE_MODIFIER_KEYBOARD_CONTROL },
        .{ c.GDK_SHIFT_MASK, c.WPE_MODIFIER_KEYBOARD_SHIFT },
        .{ c.GDK_ALT_MASK, c.WPE_MODIFIER_KEYBOARD_ALT },
        .{ c.GDK_META_MASK | c.GDK_SUPER_MASK, c.WPE_MODIFIER_KEYBOARD_META },
        .{ c.GDK_LOCK_MASK, c.WPE_MODIFIER_KEYBOARD_CAPS_LOCK },
        .{ c.GDK_BUTTON1_MASK, c.WPE_MODIFIER_POINTER_BUTTON1 },
        .{ c.GDK_BUTTON2_MASK, c.WPE_MODIFIER_POINTER_BUTTON2 },
        .{ c.GDK_BUTTON3_MASK, c.WPE_MODIFIER_POINTER_BUTTON3 },
        .{ c.GDK_BUTTON4_MASK, c.WPE_MODIFIER_POINTER_BUTTON4 },
        .{ c.GDK_BUTTON5_MASK, c.WPE_MODIFIER_POINTER_BUTTON5 },
    };
    var m: c_uint = 0;
    for (pairs) |p| {
        if (state & p[0] != 0) m |= p[1];
    }
    return m;
}

fn source(ev: ?*c.GdkEvent) c.WPEInputSource {
    const dev = c.gdk_event_get_device(ev) orelse return c.WPE_INPUT_SOURCE_MOUSE;
    return switch (c.gdk_device_get_source(dev)) {
        c.GDK_SOURCE_TOUCHPAD => c.WPE_INPUT_SOURCE_TOUCHPAD,
        c.GDK_SOURCE_TOUCHSCREEN => c.WPE_INPUT_SOURCE_TOUCHSCREEN,
        c.GDK_SOURCE_PEN => c.WPE_INPUT_SOURCE_PEN,
        c.GDK_SOURCE_KEYBOARD => c.WPE_INPUT_SOURCE_KEYBOARD,
        c.GDK_SOURCE_TRACKPOINT => c.WPE_INPUT_SOURCE_TRACKPOINT,
        else => c.WPE_INPUT_SOURCE_MOUSE,
    };
}

fn position(wd: [*c]c.GtkWidget, ev: ?*c.GdkEvent, x: *f64, y: *f64) bool {
    if (c.gdk_event_get_position(ev, x, y) == 0) return false;
    const n = c.gtk_widget_get_native(wd) orelse return false;
    var nx: f64 = 0;
    var ny: f64 = 0;
    c.gtk_native_get_surface_transform(n, &nx, &ny);
    const in: c.graphene_point_t = .{ .x = @floatCast(x.* - nx), .y = @floatCast(y.* - ny) };
    var out: c.graphene_point_t = undefined;
    if (c.gtk_widget_compute_point(@ptrCast(@alignCast(n)), wd, &in, &out) == 0) return false;
    x.* = out.x;
    y.* = out.y;
    return true;
}

fn translate(w: *WebView, ev: ?*c.GdkEvent) ?*c.WPEEvent {
    const v = w.view orelse return null;
    const wd = widget(w);
    const time = c.gdk_event_get_time(ev);
    const mods = modifiers(c.gdk_event_get_modifier_state(ev));
    const src = source(ev);
    var x: f64 = 0;
    var y: f64 = 0;
    const kind = c.gdk_event_get_event_type(ev);
    switch (kind) {
        c.GDK_MOTION_NOTIFY, c.GDK_ENTER_NOTIFY, c.GDK_LEAVE_NOTIFY => {
            _ = position(wd, ev, &x, &y);
            w.last_x = x;
            w.last_y = y;
            const t: c.WPEEventType = switch (kind) {
                c.GDK_ENTER_NOTIFY => c.WPE_EVENT_POINTER_ENTER,
                c.GDK_LEAVE_NOTIFY => c.WPE_EVENT_POINTER_LEAVE,
                else => c.WPE_EVENT_POINTER_MOVE,
            };
            return c.wpe_event_pointer_move_new(t, v, src, time, mods, x, y, 0, 0);
        },
        c.GDK_BUTTON_PRESS, c.GDK_BUTTON_RELEASE => {
            if (!position(wd, ev, &x, &y)) return null;
            const down = kind == c.GDK_BUTTON_PRESS;
            if (down) _ = c.gtk_widget_grab_focus(wd);
            const t: c.WPEEventType = if (down) c.WPE_EVENT_POINTER_DOWN else c.WPE_EVENT_POINTER_UP;
            const button = c.gdk_button_event_get_button(ev);
            const count = if (down) c.wpe_view_compute_press_count(v, x, y, button, time) else 0;
            return c.wpe_event_pointer_button_new(t, v, src, time, mods, button, x, y, count);
        },
        c.GDK_SCROLL => {
            _ = position(wd, ev, &x, &y);
            var dx: f64 = 0;
            var dy: f64 = 0;
            switch (c.gdk_scroll_event_get_direction(ev)) {
                c.GDK_SCROLL_UP => dy = -1,
                c.GDK_SCROLL_DOWN => dy = 1,
                c.GDK_SCROLL_LEFT => dx = -1,
                c.GDK_SCROLL_RIGHT => dx = 1,
                else => c.gdk_scroll_event_get_deltas(ev, &dx, &dy),
            }
            const precise = c.gdk_scroll_event_get_unit(ev) == c.GDK_SCROLL_UNIT_SURFACE;
            const stop = c.gdk_scroll_event_is_stop(ev) != 0;
            return c.wpe_event_scroll_new(v, src, time, mods, -dx, -dy, @intFromBool(precise), @intFromBool(stop), x, y);
        },
        c.GDK_KEY_PRESS, c.GDK_KEY_RELEASE => {
            const t: c.WPEEventType = if (kind == c.GDK_KEY_PRESS) c.WPE_EVENT_KEYBOARD_KEY_DOWN else c.WPE_EVENT_KEYBOARD_KEY_UP;
            return c.wpe_event_keyboard_new(t, v, c.WPE_INPUT_SOURCE_KEYBOARD, time, mods, c.gdk_key_event_get_keycode(ev), c.gdk_key_event_get_keyval(ev));
        },
        c.GDK_TOUCH_BEGIN, c.GDK_TOUCH_UPDATE, c.GDK_TOUCH_END, c.GDK_TOUCH_CANCEL => {
            if (!position(wd, ev, &x, &y)) return null;
            const t: c.WPEEventType = switch (kind) {
                c.GDK_TOUCH_BEGIN => c.WPE_EVENT_TOUCH_DOWN,
                c.GDK_TOUCH_UPDATE => c.WPE_EVENT_TOUCH_MOVE,
                c.GDK_TOUCH_END => c.WPE_EVENT_TOUCH_UP,
                else => c.WPE_EVENT_TOUCH_CANCEL,
            };
            const seq: u32 = @truncate(@intFromPtr(c.gdk_event_get_event_sequence(ev)));
            return c.wpe_event_touch_new(t, v, src, time, mods, seq, x, y);
        },
        else => return null,
    }
}

pub fn clampZoom(z: f64) f64 {
    return std.math.clamp(z, 0.3, 5.0);
}

pub const Swipe = enum { none, back, forward };

pub fn swipeResult(dx: f64) Swipe {
    if (dx > 120) return .back;
    if (dx < -120) return .forward;
    return .none;
}

fn gesture(w: *WebView, ev: ?*c.GdkEvent) bool {
    const web = w.web orelse return false;
    switch (c.gdk_event_get_event_type(ev)) {
        c.GDK_TOUCHPAD_PINCH => {
            if (c.gdk_touchpad_event_get_n_fingers(ev) != 2) return false;
            const phase = c.gdk_touchpad_event_get_gesture_phase(ev);
            if (phase == c.GDK_TOUCHPAD_GESTURE_PHASE_BEGIN) w.pinch_base = c.webkit_web_view_get_zoom_level(web);
            if (phase == c.GDK_TOUCHPAD_GESTURE_PHASE_UPDATE and w.pinch_base > 0) c.webkit_web_view_set_zoom_level(web, clampZoom(w.pinch_base * c.gdk_touchpad_event_get_pinch_scale(ev)));
            return true;
        },
        c.GDK_TOUCHPAD_SWIPE => {
            if (c.gdk_touchpad_event_get_n_fingers(ev) != 3) return false;
            const phase = c.gdk_touchpad_event_get_gesture_phase(ev);
            var dx: f64 = 0;
            var dy: f64 = 0;
            c.gdk_touchpad_event_get_deltas(ev, &dx, &dy);
            if (phase == c.GDK_TOUCHPAD_GESTURE_PHASE_BEGIN) w.swipe_dx = 0;
            w.swipe_dx += dx;
            if (phase == c.GDK_TOUCHPAD_GESTURE_PHASE_END) switch (swipeResult(w.swipe_dx)) {
                .back => if (c.webkit_web_view_can_go_back(web) != 0) c.webkit_web_view_go_back(web),
                .forward => if (c.webkit_web_view_can_go_forward(web) != 0) c.webkit_web_view_go_forward(web),
                .none => {},
            };
            return true;
        },
        else => return false,
    }
}

fn onEvent(_: ?*c.GtkEventControllerLegacy, ev: ?*c.GdkEvent, data: c.gpointer) callconv(.c) c.gboolean {
    const w = of(data);
    if (gesture(w, ev)) return 1;
    switch (c.gdk_event_get_event_type(ev)) {
        c.GDK_KEY_PRESS, c.GDK_KEY_RELEASE => if (im.filter(im.lookup(w.view), ev)) return 1,
        else => {},
    }
    const e = translate(w, ev) orelse return 0;
    defer c.wpe_event_unref(e);
    c.wpe_view_event(w.view, e);
    return 1;
}

fn focusIn(_: ?*c.GtkEventControllerFocus, data: c.gpointer) callconv(.c) void {
    if (of(data).view) |v| c.wpe_view_focus_in(v);
}

fn focusOut(_: ?*c.GtkEventControllerFocus, data: c.gpointer) callconv(.c) void {
    if (of(data).view) |v| c.wpe_view_focus_out(v);
}

fn instanceInit(inst: [*c]c.GTypeInstance, _: c.gpointer) callconv(.c) void {
    const w = of(inst);
    const wd = widget(w);
    c.gtk_widget_set_focusable(wd, 1);
    w.passwords = 1;
    c.gtk_widget_set_hexpand(wd, 1);
    c.gtk_widget_set_vexpand(wd, 1);

    const legacy = c.gtk_event_controller_legacy_new();
    _ = c.g_signal_connect_data(legacy, "event", @ptrCast(&onEvent), w, null, 0);
    c.gtk_widget_add_controller(wd, legacy);
    const focus = c.gtk_event_controller_focus_new();
    _ = c.g_signal_connect_data(focus, "enter", @ptrCast(&focusIn), w, null, 0);
    _ = c.g_signal_connect_data(focus, "leave", @ptrCast(&focusOut), w, null, 0);
    c.gtk_widget_add_controller(wd, focus);
}

fn attach(w: *WebView) void {
    const d = display();
    if (w.web == null) w.web = @ptrCast(@alignCast(c.g_object_new(c.webkit_web_view_get_type(), "display", d, @as([*c]const u8, null))));
    sites.hook(w.web.?);
    if (c.webkit_web_view_get_settings(w.web)) |st| {
        c.webkit_settings_set_enable_encrypted_media(st, 1);
        enableFeatures(st);
    }
    w.toplevel = c.wpe_display_create_toplevel(d, 1);
    w.view = c.webkit_web_view_get_wpe_view(w.web);
    if (w.view) |v| {
        c.g_object_set_data(@ptrCast(v), "sit-widget", widget(w));
        im.bind(im.lookup(v), widget(w));
        c.fotone_view_set_frame_func(v, frame, w, null);
        c.fotone_view_set_accessible_func(v, c.fotone_gtk_accessible_plugged, w, null);
        c.fotone_view_set_cursor_func(v, cursorChanged, w);
    }
    _ = c.g_signal_connect_data(w.web, "load-changed", @ptrCast(&loadChanged), w, null, 0);
    const after = c.G_CONNECT_AFTER;
    _ = c.g_signal_connect_data(w.web, "script-dialog", @ptrCast(&ui.scriptDialog), w, null, after);
    _ = c.g_signal_connect_data(w.web, "run-file-chooser", @ptrCast(&ui.runFileChooser), w, null, after);
    _ = c.g_signal_connect_data(w.web, "authenticate", @ptrCast(&ui.authenticate), w, null, after);
    _ = c.g_signal_connect_data(w.web, "show-option-menu", @ptrCast(&ui.showOptionMenu), w, null, after);
    _ = c.g_signal_connect_data(w.web, "context-menu", @ptrCast(&contextMenu), w, null, after);
    _ = c.g_signal_connect_data(w.web, "show-notification", @ptrCast(&ui.showNotification), w, null, after);
    _ = c.g_signal_connect_data(w.web, "permission-request", @ptrCast(&ui.permissionRequest), w, null, 0);
    _ = c.g_signal_connect_data(w.web, "submit-form", @ptrCast(&submitForm), w, null, after);
    printHook(w);
    if (c.webkit_web_view_get_user_content_manager(w.web)) |ucm| {
        dnr.track(ucm);
        extensions.track(ucm);
    }
    devtools.apply(w.web.?);
    c.g_object_set_data(@ptrCast(w.web), "fotone-widget", w);
    widevine.hook(w.web.?);
    files.hook(w.web.?);
    c.fotone_toplevel_set_fullscreen_func(w.toplevel, fullscreen, w, null);
    if (w.transparent != 0) applyBackground(w);
    track(w);
}

const PRINT_SCRIPT = "window.print = function () { window.webkit.messageHandlers.fotonePrint.postMessage(0); };";

var print_signal: c.guint = 0;

fn printHook(w: *WebView) void {
    const ucm = c.webkit_web_view_get_user_content_manager(w.web) orelse return;
    if (c.webkit_user_content_manager_register_script_message_handler(ucm, "fotonePrint", null) == 0) return;
    const script = c.webkit_user_script_new(PRINT_SCRIPT, c.WEBKIT_USER_CONTENT_INJECT_ALL_FRAMES, c.WEBKIT_USER_SCRIPT_INJECT_AT_DOCUMENT_START, null, null);
    defer c.webkit_user_script_unref(script);
    c.webkit_user_content_manager_add_script(ucm, script);
    _ = c.g_signal_connect_data(ucm, "script-message-received::fotonePrint", @ptrCast(&printRequested), w, null, 0);
}

fn printRequested(_: ?*c.WebKitUserContentManager, _: ?*c.JSCValue, data: c.gpointer) callconv(.c) void {
    const w = of(data);
    var handled: c.gboolean = 0;
    c.g_signal_emit(w, print_signal, 0, &handled);
    if (handled == 0) print.run(widget(w), w.web orelse return, ui.windowOf(widget(w)), null, null, true, null, null);
}

fn inspect(_: ?*c.GSimpleAction, _: ?*c.GVariant, data: c.gpointer) callconv(.c) void {
    _ = sit_web_view_show_devtools(of(data));
}

fn replaceInspect(w: *WebView, menu: *c.WebKitContextMenu) void {
    var l = c.webkit_context_menu_get_items(menu);
    while (l) |node| {
        l = node.*.next;
        const item: *c.WebKitContextMenuItem = @ptrCast(@alignCast(node.*.data));
        if (c.webkit_context_menu_item_get_stock_action(item) == c.WEBKIT_CONTEXT_MENU_ACTION_INSPECT_ELEMENT) c.webkit_context_menu_remove(menu, item);
    }
    if (!devtools.available()) return;
    const action = c.g_simple_action_new("fotone-inspect", null);
    defer c.g_object_unref(action);
    _ = c.g_signal_connect_data(action, "activate", @ptrCast(&inspect), w, null, 0);
    c.webkit_context_menu_append(menu, c.webkit_context_menu_item_new_separator());
    c.webkit_context_menu_append(menu, c.webkit_context_menu_item_new_from_gaction(@ptrCast(action), c.g_dgettext("fotone", "Inspect"), null));
}

fn contextMenu(web: ?*c.WebKitWebView, menu: ?*c.WebKitContextMenu, hit: ?*c.WebKitHitTestResult, data: c.gpointer) callconv(.c) c.gboolean {
    const w = of(data);
    if (menu) |m| replaceInspect(w, m);
    const link = if (hit) |h| (if (c.webkit_hit_test_result_context_is_link(h) != 0) c.webkit_hit_test_result_get_link_uri(h) else null) else null;
    const uri = if (link != null) link else c.webkit_web_view_get_uri(web);
    const selected = if (hit) |h| c.webkit_hit_test_result_context_is_selection(h) != 0 else false;
    const editable = if (hit) |h| c.webkit_hit_test_result_context_is_editable(h) != 0 else false;
    return @intFromBool(ui.contextMenu(widget(w), menu orelse return 0, w.last_x, w.last_y, uri, if (selected) web else null, if (editable) web else null, if (!selected and !editable and link == null) web else null));
}

fn fullscreened(win: ?*c.GtkWindow, _: ?*c.GParamSpec, data: c.gpointer) callconv(.c) void {
    const w = of(data);
    if (w.toplevel) |t| c.fotone_toplevel_set_fullscreened(t, c.gtk_window_is_fullscreen(win));
}

fn fullscreen(_: ?*c.WPEToplevel, on: c.gboolean, data: c.gpointer) callconv(.c) c.gboolean {
    const w = of(data);
    const root = c.gtk_widget_get_root(widget(w)) orelse return 0;
    if (c.g_type_check_instance_is_a(@ptrCast(@alignCast(root)), c.gtk_window_get_type()) == 0) return 0;
    const win: *c.GtkWindow = @ptrCast(@alignCast(root));
    if (w.fs_window != win) {
        forgetWindow(w);
        w.fs_window = win;
        c.g_object_add_weak_pointer(@ptrCast(win), @ptrCast(&w.fs_window));
        _ = c.g_signal_connect_data(win, "notify::fullscreened", @ptrCast(&fullscreened), w, null, 0);
    }
    if (on != 0) c.gtk_window_fullscreen(win) else c.gtk_window_unfullscreen(win);
    return 1;
}

fn forgetWindow(w: *WebView) void {
    const win = w.fs_window orelse return;
    _ = c.g_signal_handlers_disconnect_matched(win, c.G_SIGNAL_MATCH_DATA, 0, 0, null, null, w);
    c.g_object_remove_weak_pointer(@ptrCast(win), @ptrCast(&w.fs_window));
    w.fs_window = null;
}

fn constructed(o: [*c]c.GObject) callconv(.c) void {
    @as(*c.GObjectClass, @ptrCast(parent_class.?)).constructed.?(o);
    attach(of(o));
}

const PROP_WEB_VIEW = 1;
const PROP_TRANSPARENT = 2;
const PROP_PASSWORDS = 3;

fn applyBackground(w: *WebView) void {
    const web = w.web orelse return;
    var color: c.WebKitColor = if (w.transparent != 0) .{ .red = 0, .green = 0, .blue = 0, .alpha = 0 } else .{ .red = 1, .green = 1, .blue = 1, .alpha = 1 };
    c.webkit_web_view_set_background_color(web, &color);
    if (w.transparent != 0) c.gtk_widget_add_css_class(widget(w), "transparent") else c.gtk_widget_remove_css_class(widget(w), "transparent");
}

fn setProperty(o: [*c]c.GObject, id: c.guint, value: [*c]const c.GValue, _: ?*c.GParamSpec) callconv(.c) void {
    const w = of(o);
    switch (id) {
        PROP_WEB_VIEW => if (c.g_value_dup_object(value)) |web| {
            w.web = @ptrCast(@alignCast(web));
        },
        PROP_TRANSPARENT => sit_web_view_set_transparent(w, c.g_value_get_boolean(value)),
        PROP_PASSWORDS => sit_web_view_set_passwords(w, c.g_value_get_boolean(value)),
        else => {},
    }
}

fn getProperty(o: [*c]c.GObject, id: c.guint, value: [*c]c.GValue, _: ?*c.GParamSpec) callconv(.c) void {
    switch (id) {
        PROP_WEB_VIEW => c.g_value_set_object(value, of(o).web),
        PROP_TRANSPARENT => c.g_value_set_boolean(value, of(o).transparent),
        PROP_PASSWORDS => c.g_value_set_boolean(value, of(o).passwords),
        else => {},
    }
}

fn dispose(o: [*c]c.GObject) callconv(.c) void {
    const w = of(o);
    cancelNudge(w);
    if (views) |list| _ = c.g_ptr_array_remove(list, w);
    c.fotone_gtk_accessible_clear(widget(w));
    if (w.state) |st| c.webkit_web_view_session_state_unref(st);
    w.state = null;
    if (w.view) |v| {
        c.fotone_view_set_frame_func(v, null, null, null);
        c.fotone_view_set_accessible_func(v, null, null, null);
        c.fotone_view_set_cursor_func(v, null, null);
        c.wpe_view_set_toplevel(v, null);
    }
    w.view = null;
    if (w.web) |p| {
        c.g_object_set_data(@ptrCast(p), "fotone-widget", null);
        _ = c.g_signal_handlers_disconnect_matched(p, c.G_SIGNAL_MATCH_DATA, 0, 0, null, null, w);
        if (c.webkit_web_view_get_user_content_manager(p)) |ucm| _ = c.g_signal_handlers_disconnect_matched(ucm, c.G_SIGNAL_MATCH_DATA, 0, 0, null, null, w);
        c.g_object_unref(p);
    }
    w.web = null;
    forgetWindow(w);
    if (w.toplevel) |p| {
        c.fotone_toplevel_set_fullscreen_func(p, null, null, null);
        c.g_object_unref(p);
    }
    w.toplevel = null;
    if (w.texture) |p| c.g_object_unref(p);
    w.texture = null;
    @as(*c.GObjectClass, @ptrCast(parent_class.?)).dispose.?(o);
}

fn classInit(klass: c.gpointer, _: c.gpointer) callconv(.c) void {
    parent_class = @ptrCast(@alignCast(c.g_type_class_peek_parent(klass)));
    const oc: *c.GObjectClass = @ptrCast(@alignCast(klass));
    oc.dispose = dispose;
    oc.constructed = constructed;
    oc.set_property = setProperty;
    oc.get_property = getProperty;
    c.g_object_class_install_property(oc, PROP_WEB_VIEW, c.g_param_spec_object("web-view", null, null, c.webkit_web_view_get_type(), c.G_PARAM_READWRITE | c.G_PARAM_CONSTRUCT_ONLY | c.G_PARAM_STATIC_STRINGS));
    c.g_object_class_install_property(oc, PROP_PASSWORDS, c.g_param_spec_boolean("passwords", null, null, 1, c.G_PARAM_READWRITE | c.G_PARAM_EXPLICIT_NOTIFY | c.G_PARAM_STATIC_STRINGS));
    c.g_object_class_install_property(oc, PROP_TRANSPARENT, c.g_param_spec_boolean("transparent", null, null, 0, c.G_PARAM_READWRITE | c.G_PARAM_EXPLICIT_NOTIFY | c.G_PARAM_STATIC_STRINGS));
    print_signal = c.g_signal_new("print-requested", c.G_TYPE_FROM_CLASS(klass), c.G_SIGNAL_RUN_LAST, 0, c.g_signal_accumulator_true_handled, null, c.g_cclosure_marshal_generic, c.G_TYPE_BOOLEAN, 0);
    const wc: *c.GtkWidgetClass = @ptrCast(@alignCast(klass));
    wc.snapshot = snapshot;
    wc.size_allocate = sizeAllocate;
    wc.map = map;
    wc.unmap = unmap;
    c.gtk_widget_class_set_css_name(wc, "webview");
}

pub export fn sit_web_view_get_type() c.GType {
    return getType();
}

pub export fn sit_web_view_new() [*c]c.GtkWidget {
    return @ptrCast(@alignCast(c.g_object_new(getType(), @as([*c]const u8, null))));
}

pub export fn sit_web_view_new_with_web_view(web: ?*c.WebKitWebView) [*c]c.GtkWidget {
    return @ptrCast(@alignCast(c.g_object_new(getType(), "web-view", web, @as([*c]const u8, null))));
}

pub export fn sit_web_view_get_display() ?*c.WPEDisplay {
    return display();
}

pub export fn sit_web_view_get_web_view(self: *WebView) ?*c.WebKitWebView {
    return self.web;
}

pub export fn sit_web_view_set_transparent(self: *WebView, transparent: c.gboolean) void {
    if ((self.transparent != 0) == (transparent != 0)) return;
    self.transparent = @intFromBool(transparent != 0);
    applyBackground(self);
    c.g_object_notify(@ptrCast(self), "transparent");
}

pub export fn sit_web_view_get_transparent(self: *WebView) c.gboolean {
    return self.transparent;
}

pub export fn sit_web_view_get_frame(self: *WebView) ?*c.GdkTexture {
    return self.texture;
}

pub export fn sit_web_view_set_passwords(self: *WebView, enabled: c.gboolean) void {
    if ((self.passwords != 0) == (enabled != 0)) return;
    self.passwords = @intFromBool(enabled != 0);
    c.g_object_notify(@ptrCast(self), "passwords");
}

pub export fn sit_web_view_get_passwords(self: *WebView) c.gboolean {
    return self.passwords;
}

pub export fn sit_web_view_new_for_web_app(id: [*:0]const u8) [*c]c.GtkWidget {
    const session = webapp.session(id);
    defer if (session) |s| c.g_object_unref(s);
    const web = c.g_object_new(c.webkit_web_view_get_type(), "display", display(), "network-session", session, @as([*c]const u8, null));
    defer c.g_object_unref(web);
    c.g_object_set_data_full(@ptrCast(@alignCast(web)), c.FOTONE_PERMISSION_APP_KEY, c.g_strdup(id), c.g_free);
    return sit_web_view_new_with_web_view(@ptrCast(@alignCast(web)));
}

pub export fn sit_web_view_install_web_app(self: *WebView, name: [*:0]const u8, err: [*c][*c]c.GError) ?[*:0]u8 {
    const web = self.web orelse return null;
    const uri = c.webkit_web_view_get_uri(web) orelse return null;
    const id = webapp.appId(uri) orelse return null;
    defer c.g_free(id);
    const texture = webapp.pageIcon(web);
    defer if (texture) |t| c.g_object_unref(t);
    return webapp.install(id, name, uri, texture, err);
}

pub export fn sit_web_view_print(self: *WebView, parent: ?*c.GtkWindow, ps: ?*c.GtkPrintSettings, setup: ?*c.GtkPageSetup, dialog: c.gboolean, done: ?print.Done, data: c.gpointer) void {
    const web = self.web orelse {
        if (done) |d| d(data, 0);
        return;
    };
    print.run(widget(self), web, parent orelse ui.windowOf(widget(self)), ps, setup, dialog != 0, done, data);
}

fn wrapWebView(web: *c.WebKitWebView) *c.GtkWidget {
    return sit_web_view_new_with_web_view(web);
}

pub export fn sit_web_view_show_devtools(self: *WebView) c.gboolean {
    const web = self.web orelse return 0;
    return @intFromBool(devtools.open(web, wrapWebView, display(), ui.windowOf(widget(self))));
}

pub export fn sit_web_view_install_extension(path: [*:0]const u8, err: [*c][*c]c.GError) [*c]u8 {
    const id = extensions.install(std.mem.span(path), display()) catch |e| {
        c.g_set_error(err, c.g_io_error_quark(), c.G_IO_ERROR_INVALID_DATA, "%s: %s", path, @errorName(e).ptr);
        return null;
    };
    return c.g_strdup(id.ptr);
}

pub export fn sit_web_view_remove_extension(id: [*:0]const u8) void {
    extensions.remove(std.mem.span(id));
}

pub export fn sit_web_view_install_rule_set(id: [*:0]const u8, rules: [*:0]const u8, done: dnr.Done, data: c.gpointer, err: [*c][*c]c.GError) c.gboolean {
    const r = dnr.install(id, std.mem.span(rules), done, data) catch {
        c.g_set_error_literal(err, c.g_io_error_quark(), c.G_IO_ERROR_INVALID_DATA, "the rules are not a declarativeNetRequest rule list");
        return 0;
    };
    r.deinit();
    return 1;
}

pub export fn sit_web_view_remove_rule_set(id: [*:0]const u8) void {
    dnr.remove(id);
}

pub export fn sit_web_view_translate(self: *WebView) void {
    pagetr.page(self.web orelse return);
}

pub export fn sit_web_view_load_uri(self: *WebView, uri: [*c]const u8) void {
    if (self.web) |p| c.webkit_web_view_load_uri(p, uri);
}

test {
    _ = files;
    _ = webapp;
    _ = print;
    _ = devtools;
    _ = privacy;
    _ = passwords;
    _ = settings;
    _ = accent;
    _ = memory;
    _ = @import("contacts.zig");
    _ = perms;
    _ = a11y;
    _ = dnr;
    _ = extensions;
    _ = widevine;
    _ = sites;
    _ = authn;
    _ = pagetr;
}

test "gestures clamp zoom and need a long swipe" {
    try std.testing.expectEqual(@as(f64, 5.0), clampZoom(9));
    try std.testing.expectEqual(@as(f64, 0.3), clampZoom(0.1));
    try std.testing.expectEqual(Swipe.back, swipeResult(200));
    try std.testing.expectEqual(Swipe.forward, swipeResult(-200));
    try std.testing.expectEqual(Swipe.none, swipeResult(40));
}

test "modifiers map onto the WPE bits" {
    try std.testing.expectEqual(@as(c.WPEModifiers, c.WPE_MODIFIER_KEYBOARD_CONTROL | c.WPE_MODIFIER_POINTER_BUTTON1), modifiers(c.GDK_CONTROL_MASK | c.GDK_BUTTON1_MASK));
    try std.testing.expectEqual(@as(c.WPEModifiers, c.WPE_MODIFIER_KEYBOARD_META), modifiers(c.GDK_SUPER_MASK));
}

pub const std_options: @import("std").Options = .{ .signal_stack_size = null };
