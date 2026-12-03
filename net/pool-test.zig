const std = @import("std");
const h3 = @import("h3.zig");
const c = h3.c;

const RequestBytes = h3.RequestBytes;

pub const Sink = extern struct {
    response: *const fn (?*anyopaque, [*]const u8, usize) callconv(.c) void,
    data: *const fn (?*anyopaque, [*]const u8, usize) callconv(.c) void,
    done: *const fn (?*anyopaque, c_int) callconv(.c) void,
};

const TaskTarget = extern struct {
    main: ?*c.GMainContext,
    sink: Sink,
    ctx: ?*anyopaque,
};

extern fn fotone_pool_new_request(*const RequestBytes, *const TaskTarget) usize;
extern fn fotone_pool_fail_task(usize) void;

extern fn fotone_pool_new_host([*]const u8, usize, u16, u16) usize;
extern fn fotone_pool_destroy_host(usize) void;
extern fn fotone_pool_add_incoming(usize, usize) bool;
extern fn fotone_pool_owns_request(usize, usize) bool;
extern fn fotone_foundation_pool_take_tasks(usize, usize) void;
extern fn fotone_foundation_pool_fail_tasks(usize) void;

extern fn fotone_h3_learn([*:0]const u8, c_uint, [*:0]const u8) void;
extern fn fotone_h3_route([*:0]const u8, c_uint) c_uint;
extern fn fotone_h3_release(?*anyopaque) void;

fn alternative(host: [*:0]const u8, port: c_uint) ?u16 {
    const found = fotone_h3_route(host, port);
    return if (found == 0) null else @intCast(found);
}

test "alt-svc routes expire, clear and survive lookups" {
    fotone_h3_learn("example.com", 443, "h3=\":443\"; ma=60");
    try std.testing.expectEqual(@as(?u16, 443), alternative("example.com", 443));
    try std.testing.expectEqual(@as(?u16, null), alternative("example.com", 8443));
    fotone_h3_learn("example.com", 443, "clear");
    try std.testing.expectEqual(@as(?u16, null), alternative("example.com", 443));
    fotone_h3_learn("example.org", 443, "h3=\":443\"; ma=0");
    try std.testing.expectEqual(@as(?u16, null), alternative("example.org", 443));
}

test "a finished task stays owned by its host until the host lets it go" {
    const Probe = struct {
        var done: u32 = 0;
        fn response(_: ?*anyopaque, _: [*]const u8, _: usize) callconv(.c) void {}
        fn data(_: ?*anyopaque, _: [*]const u8, _: usize) callconv(.c) void {}
        fn finished(ctx: ?*anyopaque, _: c_int) callconv(.c) void {
            done += 1;
            const handle: *const usize = @ptrCast(@alignCast(ctx.?));
            fotone_h3_release(@ptrFromInt(handle.*));
        }
    };
    const host = fotone_pool_new_host("example.com", "example.com".len, 443, 443);
    try std.testing.expect(host != 0);
    defer fotone_pool_destroy_host(host);
    var handle: usize = 0;
    const target = TaskTarget{ .main = null, .sink = .{ .response = Probe.response, .data = Probe.data, .done = Probe.finished }, .ctx = &handle };
    handle = fotone_pool_new_request(&RequestBytes.from("GET", "/", ""), &target);
    try std.testing.expect(handle != 0);
    try std.testing.expect(fotone_pool_add_incoming(host, handle));
    fotone_foundation_pool_take_tasks(host, 0);
    fotone_pool_fail_task(handle);
    while (c.g_main_context_iteration(null, 0) != 0) {}
    try std.testing.expectEqual(@as(u32, 1), Probe.done);
    try std.testing.expect(fotone_pool_owns_request(host, handle));
    fotone_foundation_pool_fail_tasks(host);
    while (c.g_main_context_iteration(null, 0) != 0) {}
    try std.testing.expectEqual(@as(u32, 1), Probe.done);
}
