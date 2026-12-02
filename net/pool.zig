const std = @import("std");
const h3 = @import("h3.zig");
const c = h3.c;
const policy = @import("routes.zig");

comptime {
    _ = @import("transport.zig");
}

const DISABLE_ENV = "FOTONE_HTTP3";

pub const Sink = extern struct {
    response: *const fn (?*anyopaque, [*]const u8, usize) callconv(.c) void,
    data: *const fn (?*anyopaque, [*]const u8, usize) callconv(.c) void,
    done: *const fn (?*anyopaque, c_int) callconv(.c) void,
};

const gpa = std.heap.c_allocator;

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
var routes: std.StringHashMapUnmanaged(Route) = .empty;
var hosts: Slots = .{};

const Slots = extern struct {
    items: ?[*]usize = null,
    count: usize = 0,
    capacity: usize = 0,

    fn push(self: *Slots, item: usize) bool {
        return fotone_pool_slots_push(self, item, @sizeOf(usize));
    }

    fn remove(self: *Slots, item: usize) bool {
        return fotone_pool_slots_swap_remove(self, fotone_pool_slots_find(self, item)) != 0;
    }
};

extern fn fotone_pool_slots_push(*Slots, usize, usize) bool;
extern fn fotone_pool_slots_at(*Slots, usize) usize;
extern fn fotone_pool_slots_find(*Slots, usize) usize;
extern fn fotone_pool_slots_swap_remove(*Slots, usize) usize;
extern fn fotone_pool_slots_dispose(*Slots) void;
extern fn fotone_pool_ref_inc(*i32) void;
extern fn fotone_pool_ref_drop(*i32) bool;
extern fn fotone_pool_ref_read(*i32) i32;

const String = policy.String;

fn slice(value: *const String) []const u8 {
    return value.data[0..value.length];
}

extern fn fotone_foundation_pool_learn_route(*const String, u16, *const String) void;
const RouteChoice = extern struct { port: u16, found: bool };

extern fn fotone_foundation_pool_find_route(*const String, u16, *const String, *RouteChoice) void;
extern fn fotone_foundation_pool_break_route(*const String, u16) void;

pub fn learn(host: []const u8, port: u16, value: []const u8) void {
    fotone_foundation_pool_learn_route(&String.from(host), port, &String.from(value));
}

fn routeSetting() String {
    const setting = if (std.c.getenv(DISABLE_ENV)) |value| std.mem.span(value) else "";
    return String.from(setting);
}

pub fn route(host: []const u8, port: u16) ?u16 {
    var alternative: RouteChoice = undefined;
    fotone_foundation_pool_find_route(&String.from(host), port, &routeSetting(), &alternative);
    return if (alternative.found) alternative.port else null;
}

fn routeKey(buf: []u8, host: []const u8, port: u16) ?[]const u8 {
    return std.fmt.bufPrint(buf, "{s}:{d}", .{ host, port }) catch null;
}

fn lockRegistry() callconv(.c) void {
    lock.lock();
}

fn unlockRegistry() callconv(.c) void {
    lock.unlock();
}

fn routeSlot(host: *const String, port: u16, create: bool) callconv(.c) ?*Route {
    var buf: [300]u8 = undefined;
    const key = routeKey(&buf, slice(host), port) orelse return null;
    if (routes.getPtr(key)) |slot| return slot;
    if (!create) return null;
    const owned = gpa.dupe(u8, key) catch return null;
    const slot = routes.getOrPut(gpa, owned) catch {
        gpa.free(owned);
        return null;
    };
    slot.value_ptr.* = .{};
    return slot.value_ptr;
}

fn removeRoute(host: *const String, port: u16) callconv(.c) void {
    var buf: [300]u8 = undefined;
    const key = routeKey(&buf, slice(host), port) orelse return;
    if (routes.fetchRemove(key)) |entry| gpa.free(entry.key);
}

comptime {
    @export(&lockRegistry, .{ .name = "fotone_pool_lock_registry", .visibility = .hidden });
    @export(&unlockRegistry, .{ .name = "fotone_pool_unlock_registry", .visibility = .hidden });
    @export(&routeSlot, .{ .name = "fotone_pool_route_slot", .visibility = .hidden });
    @export(&removeRoute, .{ .name = "fotone_pool_remove_route", .visibility = .hidden });
}

const ByteBuffer = extern struct {
    data: ?[*]u8 = null,
    count: usize = 0,
    capacity: usize = 0,

    fn view(self: ByteBuffer) []const u8 {
        const data = self.data orelse return &.{};
        return data[0..self.count];
    }

    fn append(self: *ByteBuffer, bytes: []const u8) bool {
        return fotone_pool_append_bytes(self, bytes.ptr, bytes.len);
    }
};

extern fn fotone_pool_append_bytes(*ByteBuffer, [*]const u8, usize) bool;
extern fn fotone_pool_dispose_bytes(*ByteBuffer) void;
extern fn fotone_pool_cancel_flag(*i32) bool;

const Event = struct {
    task: *Task,
    kind: enum { response, data, done },
    bytes: ByteBuffer = .{},
    ok: bool = false,
};

const Task = struct {
    refs: i32 = 2,
    cancelled: i32 = 0,
    main: ?*c.GMainContext,
    sink: Sink,
    ctx: ?*anyopaque,
    request: usize,
    headers: ByteBuffer = .{},
    responded: bool = false,

    fn unref(self: *Task) void {
        if (fotone_pool_ref_drop(&self.refs)) self.destroy();
    }

    fn destroy(self: *Task) void {
        fotone_pool_dispose_bytes(&self.headers);
        fotone_transport_request_free(self.request);
        gpa.destroy(self);
    }

    fn post(self: *Task, kind: @TypeOf(@as(Event, undefined).kind), bytes: []const u8, ok: bool) void {
        const ev = gpa.create(Event) catch return;
        ev.* = .{ .task = self, .kind = kind, .ok = ok };
        _ = ev.bytes.append(bytes);
        fotone_pool_ref_inc(&self.refs);
        c.g_main_context_invoke_full(self.main, c.G_PRIORITY_DEFAULT, deliver, ev, release);
    }

    fn deliver(data: ?*anyopaque) callconv(.c) c.gboolean {
        const ev: *Event = @ptrCast(@alignCast(data.?));
        const t = ev.task;
        if (fotone_pool_ref_read(&t.cancelled) != 0) return c.G_SOURCE_REMOVE;
        const bytes = ev.bytes.view();
        switch (ev.kind) {
            .response => t.sink.response(t.ctx, bytes.ptr, bytes.len),
            .data => t.sink.data(t.ctx, bytes.ptr, bytes.len),
            .done => t.sink.done(t.ctx, @intFromBool(ev.ok)),
        }
        return c.G_SOURCE_REMOVE;
    }

    fn release(data: ?*anyopaque) callconv(.c) void {
        const ev: *Event = @ptrCast(@alignCast(data.?));
        fotone_pool_dispose_bytes(&ev.bytes);
        ev.task.unref();
        gpa.destroy(ev);
    }
};

const TransportSink = extern struct {
    header: *const fn (usize, *const String, *const String) callconv(.c) void,
    data: *const fn (usize, *const String) callconv(.c) void,
    done: *const fn (usize, bool) callconv(.c) void,
};

const transport_sink: TransportSink = .{
    .header = fotone_foundation_pool_header,
    .data = fotone_foundation_pool_data,
    .done = fotone_foundation_pool_done,
};

extern fn fotone_foundation_pool_header(usize, *const String, *const String) void;
extern fn fotone_foundation_pool_data(usize, *const String) void;
extern fn fotone_foundation_pool_done(usize, bool) void;

extern fn fotone_transport_open(*const String, u16) usize;
extern fn fotone_transport_fd(usize) c_int;
extern fn fotone_transport_timeout(usize, u64) c_int;
extern fn fotone_transport_ready(usize) bool;
extern fn fotone_transport_active(usize) bool;
extern fn fotone_transport_tick(usize, bool) bool;
extern fn fotone_transport_fail(usize) void;
extern fn fotone_transport_close(usize) void;
extern fn fotone_transport_clock() u64;
extern fn fotone_transport_request(*const String, *const String, *const String, usize, *const TransportSink) usize;
extern fn fotone_transport_request_free(usize) void;
extern fn fotone_transport_submit(usize, usize) void;
extern fn fotone_transport_cancel(usize, usize) void;
extern fn fotone_transport_finished(usize) bool;
extern fn fotone_transport_request_fail(usize) void;

fn appendHeader(handle: usize, value: *const String) callconv(.c) bool {
    return taskFrom(handle).headers.append(slice(value));
}

fn appendHeaderEnd(handle: usize) callconv(.c) bool {
    return taskFrom(handle).headers.append(&.{0});
}

fn taskResponded(handle: usize) callconv(.c) bool {
    return taskFrom(handle).responded;
}

fn markTaskResponded(handle: usize) callconv(.c) void {
    taskFrom(handle).responded = true;
}

fn taskHeaderLength(handle: usize) callconv(.c) usize {
    return taskFrom(handle).headers.count;
}

fn postTaskResponse(handle: usize) callconv(.c) void {
    const task = taskFrom(handle);
    task.post(.response, task.headers.view(), false);
}

fn postTaskData(handle: usize, value: *const String) callconv(.c) void {
    taskFrom(handle).post(.data, slice(value), false);
}

fn postTaskDone(handle: usize, ok: bool) callconv(.c) void {
    taskFrom(handle).post(.done, &.{}, ok);
}

comptime {
    @export(&appendHeader, .{ .name = "fotone_pool_append_header", .visibility = .hidden });
    @export(&appendHeaderEnd, .{ .name = "fotone_pool_append_header_end", .visibility = .hidden });
    @export(&taskResponded, .{ .name = "fotone_pool_task_responded", .visibility = .hidden });
    @export(&markTaskResponded, .{ .name = "fotone_pool_task_mark_responded", .visibility = .hidden });
    @export(&taskHeaderLength, .{ .name = "fotone_pool_task_header_length", .visibility = .hidden });
    @export(&postTaskResponse, .{ .name = "fotone_pool_task_post_response", .visibility = .hidden });
    @export(&postTaskData, .{ .name = "fotone_pool_task_post_data", .visibility = .hidden });
    @export(&postTaskDone, .{ .name = "fotone_pool_task_post_done", .visibility = .hidden });
}

const Host = struct {
    name: [:0]u8,
    port: u16,
    alt_port: u16,
    mutex: Lock = .{},
    incoming: Slots = .{},
    cancels: Slots = .{},
    live: Slots = .{},
    wake: c_int,

    fn signal(self: *Host) void {
        const one: u64 = 1;
        _ = c.write(self.wake, &one, 8);
    }

    fn take(self: *Host, conn: usize) void {
        fotone_foundation_pool_take_tasks(@intFromPtr(self), conn);
    }

    fn failLive(self: *Host) void {
        fotone_foundation_pool_fail_tasks(@intFromPtr(self));
    }

    fn run(self: *Host) void {
        fotone_foundation_pool_run_host(@intFromPtr(self));
    }

    fn destroy(self: *Host) void {
        _ = c.close(self.wake);
        fotone_pool_slots_dispose(&self.incoming);
        fotone_pool_slots_dispose(&self.cancels);
        fotone_pool_slots_dispose(&self.live);
        gpa.free(self.name);
        gpa.destroy(self);
    }
};

extern fn fotone_foundation_pool_run_host(usize) void;
extern fn fotone_foundation_pool_take_tasks(usize, usize) void;
extern fn fotone_foundation_pool_fail_tasks(usize) void;

comptime {
    @export(&openHost, .{ .name = "fotone_pool_open_host", .visibility = .hidden });
    @export(&markHostBroken, .{ .name = "fotone_pool_mark_host_broken", .visibility = .hidden });
    @export(&destroyHost, .{ .name = "fotone_pool_destroy_host", .visibility = .hidden });
    @export(&readEvents, .{ .name = "fotone_pool_read_events", .visibility = .hidden });
    @export(&tickConnection, .{ .name = "fotone_pool_tick", .visibility = .hidden });
    @export(&readyConnection, .{ .name = "fotone_pool_ready", .visibility = .hidden });
    @export(&activeConnection, .{ .name = "fotone_pool_active", .visibility = .hidden });
    @export(&failConnection, .{ .name = "fotone_pool_fail_connection", .visibility = .hidden });
    @export(&closeConnection, .{ .name = "fotone_pool_close_connection", .visibility = .hidden });
    @export(&clock, .{ .name = "fotone_pool_clock", .visibility = .hidden });
}

fn hostFrom(handle: usize) *Host {
    return @ptrFromInt(handle);
}

fn openHost(handle: usize) callconv(.c) usize {
    const host = hostFrom(handle);
    return fotone_transport_open(&String.from(host.name), host.alt_port);
}

fn markHostBroken(handle: usize) callconv(.c) void {
    const host = hostFrom(handle);
    fotone_foundation_pool_break_route(&String.from(host.name), host.port);
}

fn destroyHost(handle: usize) callconv(.c) void {
    hostFrom(handle).destroy();
}

fn readEvents(host: usize, connection: usize) callconv(.c) u32 {
    const wake = hostFrom(host).wake;
    var fds = [2]c.struct_pollfd{
        .{ .fd = fotone_transport_fd(connection), .events = c.POLLIN, .revents = 0 },
        .{ .fd = wake, .events = c.POLLIN, .revents = 0 },
    };
    if (c.poll(&fds, 2, fotone_transport_timeout(connection, 1000)) <= 0) return 0;
    var events: u32 = @intFromBool(fds[0].revents != 0);
    if (fds[1].revents != 0) {
        var value: u64 = 0;
        _ = c.read(wake, &value, 8);
        events |= 2;
    }
    return events;
}

fn tickConnection(handle: usize, readable: bool) callconv(.c) bool {
    return fotone_transport_tick(handle, readable);
}

fn readyConnection(handle: usize) callconv(.c) bool {
    return fotone_transport_ready(handle);
}

fn activeConnection(handle: usize) callconv(.c) bool {
    return fotone_transport_active(handle);
}

fn failConnection(handle: usize) callconv(.c) void {
    fotone_transport_fail(handle);
}

fn closeConnection(handle: usize) callconv(.c) void {
    fotone_transport_close(handle);
}

fn clock() callconv(.c) u64 {
    return fotone_transport_clock();
}

comptime {
    @export(&lockTasks, .{ .name = "fotone_pool_lock_tasks", .visibility = .hidden });
    @export(&unlockTasks, .{ .name = "fotone_pool_unlock_tasks", .visibility = .hidden });
    @export(&taskAt, .{ .name = "fotone_pool_task_at", .visibility = .hidden });
    @export(&clearQueue, .{ .name = "fotone_pool_clear_queue", .visibility = .hidden });
    @export(&addLiveTask, .{ .name = "fotone_pool_add_live_task", .visibility = .hidden });
    @export(&removeLiveTask, .{ .name = "fotone_pool_remove_live_task", .visibility = .hidden });
    @export(&removeLiveAt, .{ .name = "fotone_pool_remove_live_at", .visibility = .hidden });
    @export(&submitTask, .{ .name = "fotone_pool_submit_task", .visibility = .hidden });
    @export(&cancelTask, .{ .name = "fotone_pool_cancel_task", .visibility = .hidden });
    @export(&taskFinished, .{ .name = "fotone_pool_task_finished", .visibility = .hidden });
    @export(&failTask, .{ .name = "fotone_pool_fail_task", .visibility = .hidden });
    @export(&dropTask, .{ .name = "fotone_pool_drop_task", .visibility = .hidden });
    @export(&takeLiveBatch, .{ .name = "fotone_pool_take_live_batch", .visibility = .hidden });
    @export(&batchTask, .{ .name = "fotone_pool_batch_task", .visibility = .hidden });
    @export(&freeBatch, .{ .name = "fotone_pool_free_batch", .visibility = .hidden });
}

const TaskQueue = enum(u32) { incoming, cancels, live };

const TaskBatch = extern struct {
    address: usize,
    count: usize,
};

fn queueFor(host: *Host, queue: TaskQueue) *Slots {
    return switch (queue) {
        .incoming => &host.incoming,
        .cancels => &host.cancels,
        .live => &host.live,
    };
}

fn taskFrom(handle: usize) *Task {
    return @ptrFromInt(handle);
}

fn lockTasks(host: usize) callconv(.c) void {
    hostFrom(host).mutex.lock();
}

fn unlockTasks(host: usize) callconv(.c) void {
    hostFrom(host).mutex.unlock();
}

fn taskAt(host: usize, queue: TaskQueue, index: usize) callconv(.c) usize {
    return fotone_pool_slots_at(queueFor(hostFrom(host), queue), index);
}

fn clearQueue(host: usize, queue: TaskQueue) callconv(.c) void {
    queueFor(hostFrom(host), queue).count = 0;
}

fn addLiveTask(host: usize, task: usize) callconv(.c) bool {
    return hostFrom(host).live.push(task);
}

fn removeLiveTask(host: usize, task: usize) callconv(.c) bool {
    return hostFrom(host).live.remove(task);
}

fn removeLiveAt(host: usize, index: usize) callconv(.c) void {
    _ = fotone_pool_slots_swap_remove(&hostFrom(host).live, index);
}

fn submitTask(conn: usize, task: usize) callconv(.c) void {
    fotone_transport_submit(conn, taskFrom(task).request);
}

fn cancelTask(conn: usize, task: usize) callconv(.c) void {
    fotone_transport_cancel(conn, taskFrom(task).request);
}

fn taskFinished(task: usize) callconv(.c) bool {
    return fotone_transport_finished(taskFrom(task).request);
}

fn failTask(handle: usize) callconv(.c) void {
    fotone_transport_request_fail(taskFrom(handle).request);
}

fn dropTask(task: usize) callconv(.c) void {
    taskFrom(task).unref();
}

fn takeLiveBatch(host: usize, batch: *TaskBatch) callconv(.c) void {
    const live = &hostFrom(host).live;
    batch.* = .{ .address = @intFromPtr(live.items), .count = live.count };
    live.* = .{};
}

fn batchTask(address: usize, index: usize) callconv(.c) usize {
    const tasks: [*]usize = @ptrFromInt(address);
    return tasks[index];
}

fn freeBatch(address: usize, _: usize) callconv(.c) void {
    var slots = Slots{ .items = @ptrFromInt(address) };
    fotone_pool_slots_dispose(&slots);
}

fn hostAt(index: usize) callconv(.c) usize {
    return fotone_pool_slots_at(&hosts, index);
}

fn hostMatches(handle: usize, name: *const String, port: u16) callconv(.c) bool {
    const host = hostFrom(handle);
    return host.port == port and std.mem.eql(u8, host.name, slice(name));
}

fn newHost(name: *const String, port: u16, alternative: u16) callconv(.c) usize {
    const host = gpa.create(Host) catch return 0;
    const wake = c.eventfd(0, c.EFD_CLOEXEC | c.EFD_NONBLOCK);
    if (wake < 0) {
        gpa.destroy(host);
        return 0;
    }
    const owned = gpa.dupeZ(u8, slice(name)) catch {
        _ = c.close(wake);
        gpa.destroy(host);
        return 0;
    };
    host.* = .{ .name = owned, .port = port, .alt_port = alternative, .wake = wake };
    return @intFromPtr(host);
}

fn rememberHost(handle: usize) callconv(.c) bool {
    return hosts.push(handle);
}

fn forgetHost(handle: usize) callconv(.c) void {
    _ = hosts.remove(handle);
}

fn launchHost(handle: usize) callconv(.c) bool {
    const thread = std.Thread.spawn(.{}, Host.run, .{hostFrom(handle)}) catch return false;
    thread.detach();
    return true;
}

fn wakeHost(handle: usize) callconv(.c) void {
    hostFrom(handle).signal();
}

const TaskTarget = struct { sink: *const Sink, ctx: ?*anyopaque, main: ?*c.GMainContext };

fn newRequest(method: *const String, path: *const String, headers: *const String, data: usize) callconv(.c) usize {
    const target: *const TaskTarget = @ptrFromInt(data);
    const task = gpa.create(Task) catch return 0;
    const request = fotone_transport_request(method, path, headers, @intFromPtr(task), &transport_sink);
    if (request == 0) {
        gpa.destroy(task);
        return 0;
    }
    task.* = .{ .main = target.main, .sink = target.sink.*, .ctx = target.ctx, .request = request };
    return @intFromPtr(task);
}

fn destroyRequest(handle: usize) callconv(.c) void {
    taskFrom(handle).destroy();
}

fn enqueueRequest(host: usize, request: usize) callconv(.c) bool {
    return hostFrom(host).incoming.push(request);
}

fn ownsRequest(host: usize, request: usize) callconv(.c) bool {
    const h = hostFrom(host);
    return fotone_pool_slots_find(&h.live, request) != h.live.count or
        fotone_pool_slots_find(&h.incoming, request) != h.incoming.count;
}

fn retainRequest(request: usize) callconv(.c) void {
    fotone_pool_ref_inc(&taskFrom(request).refs);
}

fn enqueueCancel(host: usize, request: usize) callconv(.c) bool {
    return hostFrom(host).cancels.push(request);
}

fn markCancelled(handle: usize) callconv(.c) bool {
    return fotone_pool_cancel_flag(&taskFrom(handle).cancelled);
}

comptime {
    @export(&hostAt, .{ .name = "fotone_pool_host_at", .visibility = .hidden });
    @export(&hostMatches, .{ .name = "fotone_pool_host_matches", .visibility = .hidden });
    @export(&newHost, .{ .name = "fotone_pool_new_host", .visibility = .hidden });
    @export(&rememberHost, .{ .name = "fotone_pool_remember_host", .visibility = .hidden });
    @export(&forgetHost, .{ .name = "fotone_pool_forget_host", .visibility = .hidden });
    @export(&launchHost, .{ .name = "fotone_pool_launch_host", .visibility = .hidden });
    @export(&wakeHost, .{ .name = "fotone_pool_wake_host", .visibility = .hidden });
    @export(&newRequest, .{ .name = "fotone_pool_new_request", .visibility = .hidden });
    @export(&destroyRequest, .{ .name = "fotone_pool_destroy_request", .visibility = .hidden });
    @export(&enqueueRequest, .{ .name = "fotone_pool_enqueue_request", .visibility = .hidden });
    @export(&ownsRequest, .{ .name = "fotone_pool_owns_request", .visibility = .hidden });
    @export(&retainRequest, .{ .name = "fotone_pool_retain_request", .visibility = .hidden });
    @export(&enqueueCancel, .{ .name = "fotone_pool_enqueue_cancel", .visibility = .hidden });
    @export(&markCancelled, .{ .name = "fotone_pool_mark_cancelled", .visibility = .hidden });
}

extern fn fotone_foundation_pool_start_request(*const String, u16, *const String, *const String, *const String, *const String, usize) usize;
extern fn fotone_foundation_pool_cancel_request(usize) void;
extern fn fotone_foundation_pool_release_request(usize) void;

pub export fn fotone_h3_learn(host: [*:0]const u8, port: c_uint, value: [*:0]const u8) void {
    learn(std.mem.span(host), @intCast(port), std.mem.span(value));
}

pub export fn fotone_h3_route(host: [*:0]const u8, port: c_uint) c_uint {
    return route(std.mem.span(host), @intCast(port)) orelse 0;
}

pub export fn fotone_h3_start(host: [*:0]const u8, port: c_uint, method: [*:0]const u8, path: [*:0]const u8, headers: [*]const u8, headers_len: usize, sink: *const Sink, ctx: ?*anyopaque, main: ?*c.GMainContext) ?*anyopaque {
    const target = TaskTarget{ .sink = sink, .ctx = ctx, .main = main };
    return @ptrFromInt(fotone_foundation_pool_start_request(
        &String.from(std.mem.span(host)),
        @intCast(port),
        &routeSetting(),
        &String.from(std.mem.span(method)),
        &String.from(std.mem.span(path)),
        &String.from(headers[0..headers_len]),
        @intFromPtr(&target),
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
            fotone_h3_release(ctx);
        }
    };
    const host = try gpa.create(Host);
    host.* = .{ .name = try gpa.dupeZ(u8, "example.com"), .port = 443, .alt_port = 443, .wake = c.eventfd(0, c.EFD_CLOEXEC | c.EFD_NONBLOCK) };
    defer host.destroy();
    const target = TaskTarget{ .main = null, .sink = &.{ .response = Probe.response, .data = Probe.data, .done = Probe.finished }, .ctx = null };
    const handle = newRequest(&String.from("GET"), &String.from("/"), &String.from(""), @intFromPtr(&target));
    try std.testing.expect(handle != 0);
    const task = taskFrom(handle);
    task.ctx = task;
    try std.testing.expect(host.incoming.push(handle));
    host.take(0);
    failTask(handle);
    while (c.g_main_context_iteration(null, 0) != 0) {}
    try std.testing.expectEqual(@as(u32, 1), Probe.done);
    try std.testing.expectEqual(@as(i32, 1), fotone_pool_ref_read(&task.refs));
    host.failLive();
    while (c.g_main_context_iteration(null, 0) != 0) {}
    try std.testing.expectEqual(@as(u32, 1), Probe.done);
}
