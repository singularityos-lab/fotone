const std = @import("std");
const c = @import("c.zig").c;
extern fn fotone_platform_new_screen(c.guint) [*c]c.WPEScreen;
extern fn fotone_platform_screen_rate([*c]c.WPEScreen, c_int) void;
extern fn fotone_screen_clock() i64;
extern fn fotone_screen_sleep(i64) void;

var test_ticks: u32 = 0;

fn countTick(_: [*c]c.WPEScreenSyncObserver, _: c.gpointer) callconv(.c) void {
    _ = @atomicRmw(u32, &test_ticks, .Add, 1, .acq_rel);
}

test "the screen ticks at its refresh rate only while someone listens" {
    const s = fotone_platform_new_screen(1);
    defer c.g_object_unref(s);
    fotone_platform_screen_rate(s, 100000);
    const o = c.wpe_screen_get_sync_observer(s);
    try std.testing.expect(o != null);
    const id = c.wpe_screen_sync_observer_add_callback(o, countTick, null, null);
    fotone_screen_sleep(fotone_screen_clock() + 200 * std.time.ns_per_ms);
    c.wpe_screen_sync_observer_remove_callback(o, id);
    const ticks = @atomicLoad(u32, &test_ticks, .acquire);
    try std.testing.expect(ticks >= 17 and ticks <= 22);
    fotone_screen_sleep(fotone_screen_clock() + 50 * std.time.ns_per_ms);
    try std.testing.expect(@atomicLoad(u32, &test_ticks, .acquire) <= ticks + 1);
    try std.testing.expectEqual(@as(c_int, 100000), c.wpe_screen_get_refresh_rate(s));
}
