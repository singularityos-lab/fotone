const std = @import("std");
const h3 = @import("h3.zig");
const c = h3.c;
const policy = @import("routes.zig");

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
var hosts: std.ArrayList(*Host) = .empty;

fn disabled() bool {
    const v = std.c.getenv(DISABLE_ENV) orelse return false;
    return !policy.enabled(std.mem.span(v));
}

fn routeKey(buf: []u8, host: []const u8, port: u16) []const u8 {
    return std.fmt.bufPrint(buf, "{s}:{d}", .{ host, port }) catch "";
}

pub fn learn(host: []const u8, port: u16, value: []const u8) void {
    var buf: [300]u8 = undefined;
    const key = routeKey(&buf, host, port);
    if (key.len == 0) return;
    lock.lock();
    defer lock.unlock();
    if (policy.clears(value)) {
        if (routes.fetchRemove(key)) |kv| gpa.free(kv.key);
        return;
    }
    const alt = h3.parseAltSvc(value) orelse return;
    const now = h3.now();
    if (routes.getPtr(key)) |r| {
        policy.remember(r, &alt, now);
        return;
    }
    const owned = gpa.dupe(u8, key) catch return;
    var learned: Route = .{};
    policy.remember(&learned, &alt, now);
    routes.put(gpa, owned, learned) catch gpa.free(owned);
}

pub fn route(host: []const u8, port: u16) ?u16 {
    if (disabled()) return null;
    var buf: [300]u8 = undefined;
    const key = routeKey(&buf, host, port);
    lock.lock();
    defer lock.unlock();
    const r = routes.get(key) orelse return null;
    if (!policy.available(&r, h3.now())) return null;
    return r.port;
}

fn markBroken(host: []const u8, port: u16) void {
    var buf: [300]u8 = undefined;
    const key = routeKey(&buf, host, port);
    lock.lock();
    defer lock.unlock();
    if (routes.getPtr(key)) |r| policy.deferRetry(r, h3.now());
}

const Event = struct {
    task: *Task,
    kind: enum { response, data, done },
    bytes: []u8,
    ok: bool = false,
};

const Task = struct {
    refs: std.atomic.Value(u32) = .init(2),
    cancelled: std.atomic.Value(bool) = .init(false),
    main: ?*c.GMainContext,
    sink: Sink,
    ctx: ?*anyopaque,
    req: h3.Request,
    owned: []u8,
    headers: std.ArrayList(u8) = .empty,
    responded: bool = false,

    fn unref(self: *Task) void {
        if (self.refs.fetchSub(1, .acq_rel) != 1) return;
        self.headers.deinit(gpa);
        gpa.free(self.owned);
        gpa.destroy(self);
    }

    fn post(self: *Task, kind: @TypeOf(@as(Event, undefined).kind), bytes: []const u8, ok: bool) void {
        const ev = gpa.create(Event) catch return;
        ev.* = .{ .task = self, .kind = kind, .bytes = gpa.dupe(u8, bytes) catch &.{}, .ok = ok };
        _ = self.refs.fetchAdd(1, .acq_rel);
        c.g_main_context_invoke_full(self.main, c.G_PRIORITY_DEFAULT, deliver, ev, release);
    }

    fn deliver(data: ?*anyopaque) callconv(.c) c.gboolean {
        const ev: *Event = @ptrCast(@alignCast(data.?));
        const t = ev.task;
        if (t.cancelled.load(.acquire)) return c.G_SOURCE_REMOVE;
        switch (ev.kind) {
            .response => t.sink.response(t.ctx, ev.bytes.ptr, ev.bytes.len),
            .data => t.sink.data(t.ctx, ev.bytes.ptr, ev.bytes.len),
            .done => t.sink.done(t.ctx, @intFromBool(ev.ok)),
        }
        return c.G_SOURCE_REMOVE;
    }

    fn release(data: ?*anyopaque) callconv(.c) void {
        const ev: *Event = @ptrCast(@alignCast(data.?));
        if (ev.bytes.len > 0) gpa.free(ev.bytes);
        ev.task.unref();
        gpa.destroy(ev);
    }

    fn of(ctx: ?*anyopaque) *Task {
        return @ptrCast(@alignCast(ctx.?));
    }

    fn onHeader(ctx: ?*anyopaque, name: []const u8, value: []const u8) void {
        const self = of(ctx);
        self.headers.appendSlice(gpa, name) catch return;
        self.headers.append(gpa, 0) catch return;
        self.headers.appendSlice(gpa, value) catch return;
        self.headers.append(gpa, 0) catch return;
    }

    fn respond(self: *Task) void {
        if (self.responded) return;
        self.responded = true;
        if (self.headers.items.len > 0) self.post(.response, self.headers.items, false);
    }

    fn onData(ctx: ?*anyopaque, bytes: []const u8) void {
        const self = of(ctx);
        self.respond();
        self.post(.data, bytes, false);
    }

    fn onDone(ctx: ?*anyopaque, ok: bool) void {
        const self = of(ctx);
        if (ok) self.respond();
        self.post(.done, &.{}, ok and self.responded);
    }
};

const Host = struct {
    name: [:0]u8,
    port: u16,
    alt_port: u16,
    mutex: Lock = .{},
    incoming: std.ArrayList(*Task) = .empty,
    cancels: std.ArrayList(*Task) = .empty,
    live: std.ArrayList(*Task) = .empty,
    wake: c_int,
    dead: bool = false,

    fn signal(self: *Host) void {
        const one: u64 = 1;
        _ = c.write(self.wake, &one, 8);
    }

    fn take(self: *Host, conn: ?*h3.Conn) void {
        fotone_foundation_pool_take_tasks(@intFromPtr(self), @intFromPtr(conn));
    }

    fn failLive(self: *Host) void {
        fotone_foundation_pool_fail_tasks(@intFromPtr(self));
    }

    fn retire(self: *Host) bool {
        lock.lock();
        defer lock.unlock();
        self.mutex.lock();
        defer self.mutex.unlock();
        if (self.incoming.items.len > 0) return false;
        self.dead = true;
        if (std.mem.indexOfScalar(*Host, hosts.items, self)) |i| _ = hosts.swapRemove(i);
        return true;
    }

    fn run(self: *Host) void {
        fotone_foundation_pool_run_host(@intFromPtr(self));
    }

    fn destroy(self: *Host) void {
        _ = c.close(self.wake);
        self.incoming.deinit(gpa);
        self.cancels.deinit(gpa);
        self.live.deinit(gpa);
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
    @export(&retireHost, .{ .name = "fotone_pool_retire_host", .visibility = .hidden });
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

fn connectionFrom(handle: usize) *h3.Conn {
    return @ptrFromInt(handle);
}

fn openHost(handle: usize) callconv(.c) usize {
    const host = hostFrom(handle);
    return @intFromPtr(h3.Conn.open(gpa, host.name, host.alt_port) catch return 0);
}

fn markHostBroken(handle: usize) callconv(.c) void {
    const host = hostFrom(handle);
    markBroken(host.name, host.port);
}

fn retireHost(handle: usize) callconv(.c) bool {
    return hostFrom(handle).retire();
}

fn destroyHost(handle: usize) callconv(.c) void {
    hostFrom(handle).destroy();
}

fn readEvents(host: usize, connection: usize) callconv(.c) u32 {
    const conn = connectionFrom(connection);
    const wake = hostFrom(host).wake;
    var fds = [2]c.struct_pollfd{
        .{ .fd = conn.fd, .events = c.POLLIN, .revents = 0 },
        .{ .fd = wake, .events = c.POLLIN, .revents = 0 },
    };
    if (c.poll(&fds, 2, conn.timeoutMs(1000)) <= 0) return 0;
    var events: u32 = @intFromBool(fds[0].revents != 0);
    if (fds[1].revents != 0) {
        var value: u64 = 0;
        _ = c.read(wake, &value, 8);
        events |= 2;
    }
    return events;
}

fn tickConnection(handle: usize, readable: bool) callconv(.c) bool {
    connectionFrom(handle).tick(readable) catch return false;
    return true;
}

fn readyConnection(handle: usize) callconv(.c) bool {
    return connectionFrom(handle).ready();
}

fn activeConnection(handle: usize) callconv(.c) bool {
    return connectionFrom(handle).active > 0;
}

fn failConnection(handle: usize) callconv(.c) void {
    connectionFrom(handle).failAll();
}

fn closeConnection(handle: usize) callconv(.c) void {
    connectionFrom(handle).close();
}

fn clock() callconv(.c) u64 {
    return h3.now();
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

fn queueFor(host: *Host, queue: TaskQueue) *std.ArrayList(*Task) {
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
    const items = queueFor(hostFrom(host), queue).items;
    return if (index < items.len) @intFromPtr(items[index]) else 0;
}

fn clearQueue(host: usize, queue: TaskQueue) callconv(.c) void {
    queueFor(hostFrom(host), queue).clearRetainingCapacity();
}

fn addLiveTask(host: usize, task: usize) callconv(.c) bool {
    hostFrom(host).live.append(gpa, taskFrom(task)) catch return false;
    return true;
}

fn removeLiveTask(host: usize, task: usize) callconv(.c) bool {
    const live = &hostFrom(host).live;
    const index = std.mem.indexOfScalar(*Task, live.items, taskFrom(task)) orelse return false;
    _ = live.swapRemove(index);
    return true;
}

fn removeLiveAt(host: usize, index: usize) callconv(.c) void {
    _ = hostFrom(host).live.swapRemove(index);
}

fn submitTask(conn: usize, task: usize) callconv(.c) void {
    connectionFrom(conn).submit(&taskFrom(task).req);
}

fn cancelTask(conn: usize, task: usize) callconv(.c) void {
    const request = &taskFrom(task).req;
    if (conn != 0) connectionFrom(conn).cancel(request) else request.finished = true;
}

fn taskFinished(task: usize) callconv(.c) bool {
    return taskFrom(task).req.finished;
}

fn failTask(handle: usize) callconv(.c) void {
    const task = taskFrom(handle);
    task.req.finished = true;
    Task.onDone(task, false);
}

fn dropTask(task: usize) callconv(.c) void {
    taskFrom(task).unref();
}

fn takeLiveBatch(host: usize, batch: *TaskBatch) callconv(.c) void {
    const live = hostFrom(host).live.toOwnedSlice(gpa) catch &.{};
    batch.* = .{ .address = @intFromPtr(live.ptr), .count = live.len };
}

fn batchTask(address: usize, index: usize) callconv(.c) usize {
    const tasks: [*]*Task = @ptrFromInt(address);
    return @intFromPtr(tasks[index]);
}

fn freeBatch(address: usize, count: usize) callconv(.c) void {
    const tasks: [*]*Task = @ptrFromInt(address);
    gpa.free(tasks[0..count]);
}

fn hostFor(name: []const u8, port: u16, alt_port: u16) ?*Host {
    for (hosts.items) |h| if (h.port == port and std.mem.eql(u8, h.name, name) and !h.dead) return h;
    const h = gpa.create(Host) catch return null;
    const wake = c.eventfd(0, c.EFD_CLOEXEC | c.EFD_NONBLOCK);
    if (wake < 0) {
        gpa.destroy(h);
        return null;
    }
    h.* = .{ .name = gpa.dupeZ(u8, name) catch {
        _ = c.close(wake);
        gpa.destroy(h);
        return null;
    }, .port = port, .alt_port = alt_port, .wake = wake };
    hosts.append(gpa, h) catch {
        h.destroy();
        return null;
    };
    const thread = std.Thread.spawn(.{}, Host.run, .{h}) catch {
        _ = hosts.pop();
        h.destroy();
        return null;
    };
    thread.detach();
    return h;
}

pub export fn fotone_h3_learn(host: [*:0]const u8, port: c_uint, value: [*:0]const u8) void {
    learn(std.mem.span(host), @intCast(port), std.mem.span(value));
}

pub export fn fotone_h3_route(host: [*:0]const u8, port: c_uint) c_uint {
    return route(std.mem.span(host), @intCast(port)) orelse 0;
}

pub export fn fotone_h3_start(host: [*:0]const u8, port: c_uint, method: [*:0]const u8, path: [*:0]const u8, headers: [*]const u8, headers_len: usize, sink: *const Sink, ctx: ?*anyopaque, main: ?*c.GMainContext) ?*anyopaque {
    const name = std.mem.span(host);
    const alt = route(name, @intCast(port)) orelse return null;
    const m = std.mem.span(method);
    const p = std.mem.span(path);
    const owned = gpa.alloc(u8, m.len + p.len + headers_len) catch return null;
    @memcpy(owned[0..m.len], m);
    @memcpy(owned[m.len .. m.len + p.len], p);
    @memcpy(owned[m.len + p.len ..], headers[0..headers_len]);
    const task = gpa.create(Task) catch {
        gpa.free(owned);
        return null;
    };
    task.* = .{
        .main = main,
        .sink = sink.*,
        .ctx = ctx,
        .owned = owned,
        .req = .{
            .method = owned[0..m.len],
            .path = owned[m.len .. m.len + p.len],
            .headers = owned[m.len + p.len ..],
            .sink = .{ .ctx = task, .header = Task.onHeader, .data = Task.onData, .done = Task.onDone },
        },
    };
    lock.lock();
    const h = hostFor(name, @intCast(port), alt) orelse {
        lock.unlock();
        gpa.free(owned);
        gpa.destroy(task);
        return null;
    };
    h.mutex.lock();
    h.incoming.append(gpa, task) catch {
        h.mutex.unlock();
        lock.unlock();
        gpa.free(owned);
        gpa.destroy(task);
        return null;
    };
    h.mutex.unlock();
    lock.unlock();
    h.signal();
    return task;
}

pub export fn fotone_h3_cancel(handle: ?*anyopaque) void {
    const task: *Task = @ptrCast(@alignCast(handle orelse return));
    if (task.cancelled.swap(true, .acq_rel)) return;
    lock.lock();
    for (hosts.items) |h| {
        h.mutex.lock();
        const owns = std.mem.indexOfScalar(*Task, h.live.items, task) != null or std.mem.indexOfScalar(*Task, h.incoming.items, task) != null;
        if (owns) {
            _ = task.refs.fetchAdd(1, .acq_rel);
            h.cancels.append(gpa, task) catch task.unref();
        }
        h.mutex.unlock();
        if (owns) {
            h.signal();
            break;
        }
    }
    lock.unlock();
}

pub export fn fotone_h3_release(handle: ?*anyopaque) void {
    const task: *Task = @ptrCast(@alignCast(handle orelse return));
    task.cancelled.store(true, .release);
    task.unref();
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
    const task = try gpa.create(Task);
    task.* = .{
        .main = null,
        .sink = .{ .response = Probe.response, .data = Probe.data, .done = Probe.finished },
        .ctx = task,
        .owned = try gpa.alloc(u8, 0),
        .req = .{ .method = "GET", .path = "/", .headers = "", .sink = .{ .ctx = task, .header = Task.onHeader, .data = Task.onData, .done = Task.onDone } },
    };
    try host.incoming.append(gpa, task);
    host.take(null);
    task.req.finished = true;
    Task.onDone(task, false);
    while (c.g_main_context_iteration(null, 0) != 0) {}
    try std.testing.expectEqual(@as(u32, 1), Probe.done);
    try std.testing.expectEqual(@as(u32, 1), task.refs.load(.acquire));
    host.failLive();
    while (c.g_main_context_iteration(null, 0) != 0) {}
    try std.testing.expectEqual(@as(u32, 1), Probe.done);
}
