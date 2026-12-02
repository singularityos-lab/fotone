const std = @import("std");
const h3 = @import("h3.zig");
const gpa = std.heap.c_allocator;

pub const RequestBytes = extern struct {
    method: [*]const u8,
    method_len: usize,
    path: [*]const u8,
    path_len: usize,
    headers: [*]const u8,
    headers_len: usize,

    pub fn from(method: []const u8, path: []const u8, headers: []const u8) RequestBytes {
        return .{
            .method = method.ptr,
            .method_len = method.len,
            .path = path.ptr,
            .path_len = path.len,
            .headers = headers.ptr,
            .headers_len = headers.len,
        };
    }
};

const TransportSink = extern struct {
    header: *const fn (usize, [*]const u8, usize, [*]const u8, usize) callconv(.c) void,
    data: *const fn (usize, [*]const u8, usize) callconv(.c) void,
    done: *const fn (usize, bool) callconv(.c) void,
};

const Request = struct {
    request: h3.Request,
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
        self.sink.header(self.context, name.ptr, name.len, value.ptr, value.len);
    }

    fn data(ctx: ?*anyopaque, bytes: []const u8) void {
        const self = fromContext(ctx);
        self.sink.data(self.context, bytes.ptr, bytes.len);
    }

    fn done(ctx: ?*anyopaque, ok: bool) void {
        const self = fromContext(ctx);
        self.sink.done(self.context, ok);
    }
};

fn connection(handle: usize) *h3.Conn {
    return @ptrFromInt(handle);
}

fn openConn(host: [*]const u8, length: usize, port: u16) callconv(.c) usize {
    return @intFromPtr(h3.Conn.open(gpa, host[0..length], port) catch return 0);
}

fn socketFd(handle: usize) callconv(.c) c_int {
    return connection(handle).socket.fd;
}

fn timeout(handle: usize, cap: u64) callconv(.c) c_int {
    return connection(handle).timeoutMs(cap);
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

fn newRequest(bytes: *const RequestBytes, ctx: usize, sink: *const TransportSink) callconv(.c) usize {
    const self = gpa.create(Request) catch return 0;
    self.* = .{
        .request = .{
            .method = bytes.method[0..bytes.method_len],
            .path = bytes.path[0..bytes.path_len],
            .headers = bytes.headers[0..bytes.headers_len],
            .sink = .{ .ctx = self, .header = Request.header, .data = Request.data, .done = Request.done },
        },
        .context = ctx,
        .sink = sink.*,
    };
    return @intFromPtr(self);
}

fn freeRequest(handle: usize) callconv(.c) void {
    gpa.destroy(Request.from(handle));
}

fn submit(conn: usize, request: usize) callconv(.c) void {
    connection(conn).submit(&Request.from(request).request);
}

extern fn fotone_stream_mark_finished(usize) void;
extern fn fotone_stream_finished(usize) bool;

fn cancel(conn: usize, request: usize) callconv(.c) void {
    const r = &Request.from(request).request;
    if (conn != 0) connection(conn).cancel(r) else fotone_stream_mark_finished(@intFromPtr(r));
}

fn finished(request: usize) callconv(.c) bool {
    return fotone_stream_finished(@intFromPtr(&Request.from(request).request));
}

comptime {
    @export(&openConn, .{ .name = "fotone_transport_open", .visibility = .hidden });
    @export(&socketFd, .{ .name = "fotone_transport_fd", .visibility = .hidden });
    @export(&timeout, .{ .name = "fotone_transport_timeout", .visibility = .hidden });
    @export(&tick, .{ .name = "fotone_transport_tick", .visibility = .hidden });
    @export(&fail, .{ .name = "fotone_transport_fail", .visibility = .hidden });
    @export(&closeConn, .{ .name = "fotone_transport_close", .visibility = .hidden });
    @export(&newRequest, .{ .name = "fotone_transport_request", .visibility = .hidden });
    @export(&freeRequest, .{ .name = "fotone_transport_request_free", .visibility = .hidden });
    @export(&submit, .{ .name = "fotone_transport_submit", .visibility = .hidden });
    @export(&cancel, .{ .name = "fotone_transport_cancel", .visibility = .hidden });
    @export(&finished, .{ .name = "fotone_transport_finished", .visibility = .hidden });
}
