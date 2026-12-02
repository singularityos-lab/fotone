const std = @import("std");
const h3 = @import("h3.zig");
const c = h3.c;
const policy = @import("routes.zig");

const RequestBytes = @import("transport.zig").RequestBytes;

const DISABLE_ENV = "FOTONE_HTTP3";

pub const Sink = extern struct {
    response: *const fn (?*anyopaque, [*]const u8, usize) callconv(.c) void,
    data: *const fn (?*anyopaque, [*]const u8, usize) callconv(.c) void,
    done: *const fn (?*anyopaque, c_int) callconv(.c) void,
};

const Lock = struct {
    m: c.GMutex = std.mem.zeroes(c.GMutex),

    fn lock(self: *Lock) void {
        c.g_mutex_lock(&self.m);
    }

    fn unlock(self: *Lock) void {
        c.g_mutex_unlock(&self.m);
    }
};

const Route = policy.Route;

var lock: Lock = .{};
const RouteEntry = extern struct {
    value: Route,
    next: ?*RouteEntry,
    hash: u64,
    name: [*]u8,
    length: usize,
    port: u16,
};
const RouteTable = extern struct {
    buckets: ?[*]?*RouteEntry = null,
    count: usize = 0,
    capacity: usize = 0,
    entry_size: usize = @sizeOf(RouteEntry),
    pointer_size: usize = @sizeOf(?*RouteEntry),
};
var routes: RouteTable = .{};
var hosts: Slots = .{};

const Slots = extern struct {
    items: ?[*]usize = null,
    count: usize = 0,
    capacity: usize = 0,
};

const String = policy.String;

extern fn fotone_foundation_pool_learn_route([*]const u8, usize, u16, *const String) void;
const RouteChoice = extern struct { port: u16, found: bool };

extern fn fotone_foundation_pool_find_route([*]const u8, usize, u16, *const String, *RouteChoice) void;

pub fn learn(host: []const u8, port: u16, value: []const u8) void {
    fotone_foundation_pool_learn_route(host.ptr, host.len, port, &String.from(value));
}

fn routeSetting() String {
    const setting = if (std.c.getenv(DISABLE_ENV)) |value| std.mem.span(value) else "";
    return String.from(setting);
}

pub fn route(host: []const u8, port: u16) ?u16 {
    var alternative: RouteChoice = undefined;
    fotone_foundation_pool_find_route(host.ptr, host.len, port, &routeSetting(), &alternative);
    return if (alternative.found) alternative.port else null;
}

fn lockRegistry() callconv(.c) void {
    lock.lock();
}

fn unlockRegistry() callconv(.c) void {
    lock.unlock();
}

fn routeTable() callconv(.c) *RouteTable {
    return &routes;
}

comptime {
    @export(&lockRegistry, .{ .name = "fotone_pool_lock_registry", .visibility = .hidden });
    @export(&unlockRegistry, .{ .name = "fotone_pool_unlock_registry", .visibility = .hidden });
    @export(&routeTable, .{ .name = "fotone_pool_route_table", .visibility = .hidden });
}

comptime {
    std.debug.assert(@sizeOf(c.GMutex) == @sizeOf(usize));
    std.debug.assert(@alignOf(c.GMutex) == @alignOf(usize));
    std.debug.assert(@sizeOf(c.struct_pollfd) == 8);
    std.debug.assert(@offsetOf(c.struct_pollfd, "events") == 4);
    std.debug.assert(@offsetOf(c.struct_pollfd, "revents") == 6);
    std.debug.assert(c.POLLIN == 1);
    std.debug.assert(c.EFD_CLOEXEC == 524288 and c.EFD_NONBLOCK == 2048);
}

fn poolAddress(handle: usize) callconv(.c) ?*anyopaque {
    return @ptrFromInt(handle);
}

fn poolHandle(ptr: ?*anyopaque) callconv(.c) usize {
    return @intFromPtr(ptr);
}

fn hostRegistry() callconv(.c) *Slots {
    return &hosts;
}

comptime {
    @export(&poolAddress, .{ .name = "fotone_pool_address", .visibility = .hidden });
    @export(&poolHandle, .{ .name = "fotone_pool_handle", .visibility = .hidden });
    @export(&hostRegistry, .{ .name = "fotone_pool_host_registry", .visibility = .hidden });
}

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

extern fn fotone_foundation_pool_start_request([*]const u8, usize, u16, *const String, *const RequestBytes, *const TaskTarget) usize;
extern fn fotone_foundation_pool_cancel_request(usize) void;
extern fn fotone_foundation_pool_release_request(usize) void;

pub export fn fotone_h3_learn(host: [*:0]const u8, port: c_uint, value: [*:0]const u8) void {
    learn(std.mem.span(host), @intCast(port), std.mem.span(value));
}

pub export fn fotone_h3_route(host: [*:0]const u8, port: c_uint) c_uint {
    return route(std.mem.span(host), @intCast(port)) orelse 0;
}

pub export fn fotone_h3_start(host: [*:0]const u8, port: c_uint, method: [*:0]const u8, path: [*:0]const u8, headers: [*]const u8, headers_len: usize, sink: *const Sink, ctx: ?*anyopaque, main: ?*c.GMainContext) ?*anyopaque {
    const target = TaskTarget{ .sink = sink.*, .ctx = ctx, .main = main };
    return @ptrFromInt(fotone_foundation_pool_start_request(
        host,
        std.mem.len(host),
        @intCast(port),
        &routeSetting(),
        &RequestBytes.from(std.mem.span(method), std.mem.span(path), headers[0..headers_len]),
        &target,
    ));
}

pub export fn fotone_h3_cancel(handle: ?*anyopaque) void {
    fotone_foundation_pool_cancel_request(@intFromPtr(handle));
}

pub export fn fotone_h3_release(handle: ?*anyopaque) void {
    fotone_foundation_pool_release_request(@intFromPtr(handle));
}

test "alt-svc routes expire, clear and survive lookups" {
    learn("example.com", 443, "h3=\":443\"; ma=60");
    try std.testing.expectEqual(@as(?u16, 443), route("example.com", 443));
    try std.testing.expectEqual(@as(?u16, null), route("example.com", 8443));
    learn("example.com", 443, "clear");
    try std.testing.expectEqual(@as(?u16, null), route("example.com", 443));
    learn("example.org", 443, "h3=\":443\"; ma=0");
    try std.testing.expectEqual(@as(?u16, null), route("example.org", 443));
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
