const std = @import("std");
const c = @import("c.zig").c;
const g = @import("gobject.zig");

pub const Observer = extern struct {
    parent: c.WPEScreenSyncObserver,
    running: u32,
    generation: u32,
    fd: c_int,
    crtc: c_int,
    period_ns: i64,
};

const ObserverClass = extern struct {
    parent: c.WPEScreenSyncObserverClass,
};

const ScreenObservers = extern struct {
    cached: ?*Observer,
};

pub const Screen = extern struct {
    parent: c.WPEScreen,
    observers: ScreenObservers,
};

const ScreenClass = extern struct {
    parent: c.WPEScreenClass,
};

var observer_once: g.Once = .{};
var screen_once: g.Once = .{};
var screen_parent: ?*c.GObjectClass = null;

pub fn observerType() c.GType {
    return observer_once.get(makeObserver);
}

pub fn getType() c.GType {
    return screen_once.get(makeScreen);
}

fn makeObserver() c.GType {
    return g.register(c.wpe_screen_sync_observer_get_type(), "FotoneScreenSyncObserver", ObserverClass, Observer, observerClassInit, observerInit);
}

fn makeScreen() c.GType {
    return g.register(c.wpe_screen_get_type(), "FotoneScreen", ScreenClass, Screen, screenClassInit, null);
}

fn observerOf(p: anytype) *Observer {
    return @ptrCast(@alignCast(p));
}

fn screenOf(p: anytype) *Screen {
    return @ptrCast(@alignCast(p));
}

fn observerInit(inst: [*c]c.GTypeInstance, _: c.gpointer) callconv(.c) void {
    const o = observerOf(inst);
    o.fd = -1;
    o.crtc = -1;
    o.period_ns = std.time.ns_per_s / 60;
}

extern fn fotone_screen_clock() i64;
extern fn fotone_screen_sleep(i64) void;
extern fn fotone_screen_wait_vblank(c_int, c_int, *c.drmVBlank) bool;
extern fn fotone_screen_get_observer(*ScreenObservers) ?*c.WPEScreenSyncObserver;
extern fn fotone_screen_release_observer(*ScreenObservers) void;
extern fn fotone_screen_init(*c.WPEScreen) void;
extern fn fotone_screen_set_rate(*ScreenObservers, *c.WPEScreen, c_int) void;
extern fn fotone_screen_set_vblank(*ScreenObservers, c_int, c_int) void;
extern fn fotone_screen_start(*Observer) void;
extern fn fotone_screen_worker(?*anyopaque) ?*anyopaque;

comptime {
    std.debug.assert(c.CLOCK_MONOTONIC == 1 and c.TIMER_ABSTIME == 1 and c.EINTR == 4);
    std.debug.assert(@sizeOf(c.struct_timespec) == 16);
    std.debug.assert(@offsetOf(c.struct_timespec, "tv_nsec") == 8);
    std.debug.assert(c.DRM_VBLANK_RELATIVE == 1 and c.DRM_VBLANK_SECONDARY == 0x20000000);
    std.debug.assert(c.DRM_VBLANK_HIGH_CRTC_SHIFT == 1 and c.DRM_VBLANK_HIGH_CRTC_MASK == 0x3e);
    std.debug.assert(@sizeOf(c.pthread_t) == @sizeOf(usize));
    @export(&beginGeneration, .{ .name = "fotone_screen_begin_generation", .visibility = .hidden });
    @export(&createWorker, .{ .name = "fotone_screen_create_worker", .visibility = .hidden });
    std.debug.assert(@offsetOf(c.drmVBlankReq, "type") == 0);
    std.debug.assert(@offsetOf(c.drmVBlankReq, "sequence") == 4);
    std.debug.assert(@offsetOf(c.drmVBlankReq, "signal") == 8);
    @export(&makeSyncObserver, .{ .name = "fotone_screen_new_observer", .visibility = .hidden });
    @export(&stopObserver, .{ .name = "fotone_screen_stop_observer", .visibility = .hidden });
    @export(&writePeriod, .{ .name = "fotone_screen_write_period", .visibility = .hidden });
    @export(&writeVBlank, .{ .name = "fotone_screen_write_vblank", .visibility = .hidden });
    @export(&live, .{ .name = "fotone_screen_observer_live", .visibility = .hidden });
    @export(&waitVBlank, .{ .name = "fotone_screen_observer_vblank", .visibility = .hidden });
    @export(&readPeriod, .{ .name = "fotone_screen_observer_period", .visibility = .hidden });
    @export(&sync, .{ .name = "fotone_screen_observer_sync", .visibility = .hidden });
}

fn waitVBlank(o: *Observer) callconv(.c) bool {
    const fd = @atomicLoad(c_int, &o.fd, .acquire);
    const crtc = @atomicLoad(c_int, &o.crtc, .acquire);
    var request = std.mem.zeroes(c.drmVBlank);
    return fotone_screen_wait_vblank(fd, crtc, &request);
}

fn live(o: *Observer, generation: u32) callconv(.c) bool {
    return @atomicLoad(u32, &o.running, .acquire) != 0 and @atomicLoad(u32, &o.generation, .acquire) == generation;
}

fn readPeriod(o: *Observer) callconv(.c) i64 {
    return @atomicLoad(i64, &o.period_ns, .acquire);
}

fn sync(o: *Observer) callconv(.c) void {
    const inst: *c.GTypeInstance = @ptrCast(@alignCast(o));
    const oc: *c.WPEScreenSyncObserverClass = @ptrCast(@alignCast(inst.g_class));
    oc.sync.?(&o.parent);
}

fn beginGeneration(o: *Observer) callconv(.c) u32 {
    const generation = @atomicRmw(u32, &o.generation, .Add, 1, .acq_rel) + 1;
    @atomicStore(u32, &o.running, 1, .release);
    return generation;
}

fn createWorker(thread: *c.pthread_t, job: *anyopaque) callconv(.c) c_int {
    return c.pthread_create(thread, null, fotone_screen_worker, job);
}

fn start(observer: [*c]c.WPEScreenSyncObserver) callconv(.c) void {
    fotone_screen_start(observerOf(observer));
}

fn stop(observer: [*c]c.WPEScreenSyncObserver) callconv(.c) void {
    stopObserver(observerOf(observer));
}

fn observerClassInit(klass: c.gpointer, _: c.gpointer) callconv(.c) void {
    const oc: *c.WPEScreenSyncObserverClass = @ptrCast(@alignCast(klass));
    oc.start = start;
    oc.stop = stop;
}

fn makeSyncObserver() callconv(.c) *Observer {
    return observerOf(c.g_object_new(observerType(), null));
}

fn syncObserver(target: [*c]c.WPEScreen) callconv(.c) [*c]c.WPEScreenSyncObserver {
    return fotone_screen_get_observer(&screenOf(target).observers);
}

fn stopObserver(o: *Observer) callconv(.c) void {
    @atomicStore(u32, &o.running, 0, .release);
}

fn writePeriod(o: *Observer, period: i64) callconv(.c) void {
    @atomicStore(i64, &o.period_ns, period, .release);
}

fn writeVBlank(o: *Observer, fd: c_int, crtc: c_int) callconv(.c) void {
    @atomicStore(c_int, &o.crtc, crtc, .release);
    @atomicStore(c_int, &o.fd, fd, .release);
}

fn screenFinalize(o: [*c]c.GObject) callconv(.c) void {
    fotone_screen_release_observer(&screenOf(o).observers);
    screen_parent.?.finalize.?(o);
}

fn screenClassInit(klass: c.gpointer, _: c.gpointer) callconv(.c) void {
    screen_parent = @ptrCast(@alignCast(c.g_type_class_peek_parent(klass)));
    g.objectClass(klass).finalize = screenFinalize;
    const sc: *c.WPEScreenClass = @ptrCast(@alignCast(klass));
    sc.get_sync_observer = syncObserver;
}

pub fn new(id: u32) *Screen {
    const s = screenOf(c.g_object_new(getType(), "id", @as(c.guint, id), @as(?*anyopaque, null)));
    fotone_screen_init(&s.parent);
    return s;
}

pub fn setRate(s: *Screen, refresh: c_int) void {
    fotone_screen_set_rate(&s.observers, &s.parent, refresh);
}

pub fn setVBlank(s: *Screen, fd: c_int, crtc: c_int) void {
    fotone_screen_set_vblank(&s.observers, fd, crtc);
}

var test_ticks: u32 = 0;

fn countTick(_: [*c]c.WPEScreenSyncObserver, _: c.gpointer) callconv(.c) void {
    _ = @atomicRmw(u32, &test_ticks, .Add, 1, .acq_rel);
}

test "the screen ticks at its refresh rate only while someone listens" {
    const s = new(1);
    defer c.g_object_unref(s);
    setRate(s, 100000);
    const o = c.wpe_screen_get_sync_observer(&s.parent);
    try std.testing.expect(o != null);
    const id = c.wpe_screen_sync_observer_add_callback(o, countTick, null, null);
    fotone_screen_sleep(fotone_screen_clock() + 200 * std.time.ns_per_ms);
    c.wpe_screen_sync_observer_remove_callback(o, id);
    const ticks = @atomicLoad(u32, &test_ticks, .acquire);
    try std.testing.expect(ticks >= 17 and ticks <= 22);
    fotone_screen_sleep(fotone_screen_clock() + 50 * std.time.ns_per_ms);
    try std.testing.expect(@atomicLoad(u32, &test_ticks, .acquire) <= ticks + 1);
    try std.testing.expectEqual(@as(c_int, 100000), c.wpe_screen_get_refresh_rate(&s.parent));
}
