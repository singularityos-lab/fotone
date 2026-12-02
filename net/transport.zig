const std = @import("std");
const h3 = @import("h3.zig");
const String = @import("routes.zig").String;
const gpa = std.heap.c_allocator;

const TransportSink = extern struct {
    header: *const fn (usize, *const String, *const String) callconv(.c) void,
    data: *const fn (usize, *const String) callconv(.c) void,
    done: *const fn (usize, bool) callconv(.c) void,
};

const Request = struct {
    request: h3.Request,
    backing: []u8,
    context: usize,
    sink: TransportSink,

    fn from(handle: usize) *Request {
        return @ptrFromInt(handle);
    }

    fn fromContext(ctx: ?*anyopaque) *Request {
        return @ptrCast(@alignCast(ctx.?));
    }

    fn header(ctx: ?*anyopaque, name: []const u8, value: []const u8) void {
        const self = fromContext(ctx);
        self.sink.header(self.context, &String.from(name), &String.from(value));
    }

    fn data(ctx: ?*anyopaque, bytes: []const u8) void {
        const self = fromContext(ctx);
        self.sink.data(self.context, &String.from(bytes));
    }

    fn done(ctx: ?*anyopaque, ok: bool) void {
        const self = fromContext(ctx);
        self.sink.done(self.context, ok);
    }
};

fn connection(handle: usize) *h3.Conn {
    return @ptrFromInt(handle);
}

fn openConn(host: *const String, port: u16) callconv(.c) usize {
    return @intFromPtr(h3.Conn.open(gpa, host.data[0..host.length], port) catch return 0);
}

fn socketFd(handle: usize) callconv(.c) c_int {
    return connection(handle).fd;
}

fn timeout(handle: usize, cap: u64) callconv(.c) c_int {
    return connection(handle).timeoutMs(cap);
}

fn ready(handle: usize) callconv(.c) bool {
    return connection(handle).ready();
}

fn active(handle: usize) callconv(.c) bool {
    return connection(handle).active > 0;
}

fn tick(handle: usize, readable: bool) callconv(.c) bool {
    connection(handle).tick(readable) catch return false;
    return true;
}

fn fail(handle: usize) callconv(.c) void {
    connection(handle).failAll();
}

fn closeConn(handle: usize) callconv(.c) void {
    connection(handle).close();
}

fn clock() callconv(.c) u64 {
    return h3.now();
}

fn newRequest(method: *const String, path: *const String, headers: *const String, ctx: usize, sink: *const TransportSink) callconv(.c) usize {
    const pathEnd = std.math.add(usize, method.length, path.length) catch return 0;
    const size = std.math.add(usize, pathEnd, headers.length) catch return 0;
    const backing = gpa.alloc(u8, size) catch return 0;
    const self = gpa.create(Request) catch {
        gpa.free(backing);
        return 0;
    };
    @memcpy(backing[0..method.length], method.data[0..method.length]);
    @memcpy(backing[method.length..pathEnd], path.data[0..path.length]);
    @memcpy(backing[pathEnd..], headers.data[0..headers.length]);
    self.* = .{
        .request = .{
            .method = backing[0..method.length],
            .path = backing[method.length..pathEnd],
            .headers = backing[pathEnd..],
            .sink = .{ .ctx = self, .header = Request.header, .data = Request.data, .done = Request.done },
        },
        .backing = backing,
        .context = ctx,
        .sink = sink.*,
    };
    return @intFromPtr(self);
}

fn freeRequest(handle: usize) callconv(.c) void {
    const self = Request.from(handle);
    gpa.free(self.backing);
    gpa.destroy(self);
}

fn submit(conn: usize, request: usize) callconv(.c) void {
    connection(conn).submit(&Request.from(request).request);
}

fn cancel(conn: usize, request: usize) callconv(.c) void {
    const r = &Request.from(request).request;
    if (conn != 0) connection(conn).cancel(r) else r.finished = true;
}

fn finished(request: usize) callconv(.c) bool {
    return Request.from(request).request.finished;
}

fn failRequest(request: usize) callconv(.c) void {
    const self = Request.from(request);
    self.request.finished = true;
    self.sink.done(self.context, false);
}

comptime {
    @export(&openConn, .{ .name = "fotone_transport_open", .visibility = .hidden });
    @export(&socketFd, .{ .name = "fotone_transport_fd", .visibility = .hidden });
    @export(&timeout, .{ .name = "fotone_transport_timeout", .visibility = .hidden });
    @export(&ready, .{ .name = "fotone_transport_ready", .visibility = .hidden });
    @export(&active, .{ .name = "fotone_transport_active", .visibility = .hidden });
    @export(&tick, .{ .name = "fotone_transport_tick", .visibility = .hidden });
    @export(&fail, .{ .name = "fotone_transport_fail", .visibility = .hidden });
    @export(&closeConn, .{ .name = "fotone_transport_close", .visibility = .hidden });
    @export(&clock, .{ .name = "fotone_transport_clock", .visibility = .hidden });
    @export(&newRequest, .{ .name = "fotone_transport_request", .visibility = .hidden });
    @export(&freeRequest, .{ .name = "fotone_transport_request_free", .visibility = .hidden });
    @export(&submit, .{ .name = "fotone_transport_submit", .visibility = .hidden });
    @export(&cancel, .{ .name = "fotone_transport_cancel", .visibility = .hidden });
    @export(&finished, .{ .name = "fotone_transport_finished", .visibility = .hidden });
    @export(&failRequest, .{ .name = "fotone_transport_request_fail", .visibility = .hidden });
}
