const std = @import("std");
const h3 = @import("h3.zig");
const c = h3.c;
const String = @import("routes.zig").String;
const allocator = std.heap.c_allocator;

const UrlParts = extern struct {
    host_start: u64,
    host_end: u64,
    path_start: u64,
    port: u16,
};

const Session = struct {
    arena: std.heap.ArenaAllocator,
    conn: *h3.Conn,
    path: []const u8,
    responses: []h3.Response = &.{},

    fn from(handle: usize) *Session {
        return @ptrFromInt(handle);
    }
};

const Result = enum(u32) {
    success,
    quic,
    http3,
    closed,
    timeout,
    resolve,
    socket,
    tls,
    invalid,
    overflow,
    memory,
    zero_count,

    fn from(err: h3.Error) Result {
        return switch (err) {
            error.Quic => .quic,
            error.Http3 => .http3,
            error.Closed => .closed,
            error.Timeout => .timeout,
            error.Resolve => .resolve,
            error.Socket => .socket,
            error.Tls => .tls,
        };
    }
};

export fn fotone_cli_error(code: Result) void {
    const name: [:0]const u8 = switch (code) {
        .quic => "Quic",
        .http3 => "Http3",
        .closed => "Closed",
        .timeout => "Timeout",
        .resolve => "Resolve",
        .socket => "Socket",
        .tls => "Tls",
        .invalid => "InvalidCharacter",
        .overflow => "Overflow",
        .memory => "OutOfMemory",
        .zero_count => "InvalidCount",
        .success => unreachable,
    };
    switch (code) {
        .invalid, .overflow, .memory, .zero_count => _ = c.fprintf(c.stderr, "error: %s\n", name.ptr),
        else => _ = c.fprintf(c.stderr, "fotone-h3: %s\n", name.ptr),
    }
}

export fn fotone_cli_open(raw: *const String, parts: *const UrlParts, out: *usize) Result {
    const uri = raw.data[0..raw.length];
    const state = allocator.create(Session) catch return .memory;
    state.arena = std.heap.ArenaAllocator.init(allocator);
    const conn = h3.Conn.open(state.arena.allocator(), uri[@intCast(parts.host_start)..@intCast(parts.host_end)], parts.port) catch |err| {
        state.arena.deinit();
        allocator.destroy(state);
        return .from(err);
    };
    state.conn = conn;
    state.path = if (parts.path_start == uri.len) "/" else uri[@intCast(parts.path_start)..];
    state.responses = &.{};
    out.* = @intFromPtr(state);
    return .success;
}

export fn fotone_cli_fetch(handle: usize, count: usize, limit: u64, verb: *const String, headers: *const String) Result {
    const state = Session.from(handle);
    const arena = state.arena.allocator();
    state.responses = arena.alloc(h3.Response, count) catch return .memory;
    const requests = arena.alloc(h3.Request, count) catch return .memory;
    for (state.responses, requests) |*resp, *request| {
        resp.* = .{ .gpa = arena };
        request.* = .{ .method = verb.data[0..verb.length], .path = state.path, .headers = headers.data[0..headers.length], .sink = resp.sink() };
    }
    h3.fetch(state.conn, requests, limit) catch |err| return .from(err);
    return .success;
}

export fn fotone_cli_status(handle: usize, index: usize) u16 {
    return Session.from(handle).responses[index].status;
}

export fn fotone_cli_ok(handle: usize, index: usize) bool {
    return Session.from(handle).responses[index].ok;
}

export fn fotone_cli_bytes(handle: usize, index: usize) usize {
    return Session.from(handle).responses[index].body.items.len;
}

export fn fotone_cli_handshake(handle: usize) u64 {
    return Session.from(handle).conn.handshake_ns;
}

export fn fotone_cli_clock() u64 {
    return h3.now();
}

export fn fotone_cli_close(handle: usize) void {
    const state = Session.from(handle);
    state.conn.close();
    state.arena.deinit();
    allocator.destroy(state);
}
