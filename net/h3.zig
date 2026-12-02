const std = @import("std");
pub const c = @cImport({
    @cUndef("_FORTIFY_SOURCE");
    @cInclude("h3.h");
});

const routes = @import("routes.zig");

pub extern "c" fn main(argc: c_int, argv: [*][*:0]u8) c_int;

pub const Url = routes.Url;
pub const parseUrl = routes.parseUrl;
pub const AltSvc = routes.Alternative;
pub const parseAltSvc = routes.parse;

pub const Error = error{ Resolve, Socket, Tls, Quic, Http3, Timeout, Closed };

pub fn now() u64 {
    var ts: c.struct_timespec = undefined;
    _ = c.clock_gettime(c.CLOCK_MONOTONIC, &ts);
    return @as(u64, @intCast(ts.tv_sec)) * std.time.ns_per_s + @as(u64, @intCast(ts.tv_nsec));
}

fn random(dest: [*c]u8, len: usize) void {
    _ = c.gnutls_rnd(c.GNUTLS_RND_RANDOM, dest, len);
}

pub const Sink = struct {
    ctx: ?*anyopaque,
    header: *const fn (?*anyopaque, []const u8, []const u8) void,
    data: *const fn (?*anyopaque, []const u8) void,
    done: *const fn (?*anyopaque, bool) void,
};

pub const Request = struct {
    method: []const u8,
    path: []const u8,
    headers: []const u8,
    sink: Sink,
    stream: i64 = -1,
    finished: bool = false,
};

pub const Conn = struct {
    gpa: std.mem.Allocator,
    host_z: [:0]u8,
    port: u16,
    fd: c_int = -1,
    local: c.struct_sockaddr_storage = undefined,
    local_len: c.socklen_t = @sizeOf(c.struct_sockaddr_storage),
    remote: c.struct_sockaddr_storage = undefined,
    remote_len: c.socklen_t = 0,
    path: c.ngtcp2_path = undefined,
    conn: ?*c.ngtcp2_conn = null,
    h3: ?*c.nghttp3_conn = null,
    session: c.gnutls_session_t = null,
    cred: c.gnutls_certificate_credentials_t = null,
    ref: c.ngtcp2_crypto_conn_ref = undefined,
    waiting: std.ArrayList(*Request) = .empty,
    active: usize = 0,
    start: u64 = 0,
    handshake_ns: u64 = 0,
    broken: bool = false,

    fn of(user: ?*anyopaque) *Conn {
        return @ptrCast(@alignCast(user.?));
    }

    fn req(stream_user: ?*anyopaque) ?*Request {
        return @ptrCast(@alignCast(stream_user orelse return null));
    }

    pub fn open(gpa: std.mem.Allocator, host: []const u8, port: u16) Error!*Conn {
        const self = gpa.create(Conn) catch return error.Resolve;
        self.* = .{ .gpa = gpa, .host_z = gpa.dupeZ(u8, host) catch {
            gpa.destroy(self);
            return error.Resolve;
        }, .port = port };
        self.start = now();
        errdefer self.close();
        try fotone_foundation_conn_initialize(@intFromPtr(self)).check();
        return self;
    }

    pub fn close(self: *Conn) void {
        fotone_foundation_conn_close(@intFromPtr(self));
    }

    fn getConn(ref: [*c]c.ngtcp2_crypto_conn_ref) callconv(.c) ?*c.ngtcp2_conn {
        return of(ref.*.user_data).conn;
    }

    fn onRand(dest: [*c]u8, len: usize, _: [*c]const c.ngtcp2_rand_ctx) callconv(.c) void {
        random(dest, len);
    }

    fn onNewCid(_: ?*c.ngtcp2_conn, cid: [*c]c.ngtcp2_cid, token: [*c]u8, len: usize, _: ?*anyopaque) callconv(.c) c_int {
        random(&cid.*.data[0], len);
        cid.*.datalen = len;
        random(token, c.NGTCP2_STATELESS_RESET_TOKENLEN);
        return 0;
    }

    fn onHandshake(_: ?*c.ngtcp2_conn, user: ?*anyopaque) callconv(.c) c_int {
        return callbackResult(fotone_foundation_h3_handshake(@intFromPtr(of(user))));
    }

    fn onMoreStreams(_: ?*c.ngtcp2_conn, _: u64, user: ?*anyopaque) callconv(.c) c_int {
        of(user).submitWaiting();
        return 0;
    }

    fn consume(self: *Conn, stream: i64, n: usize) void {
        _ = c.ngtcp2_conn_extend_max_stream_offset(self.conn, stream, n);
        c.ngtcp2_conn_extend_max_offset(self.conn, n);
    }

    fn onStreamData(_: ?*c.ngtcp2_conn, flags: u32, stream: i64, _: u64, data: [*c]const u8, len: usize, user: ?*anyopaque, _: ?*anyopaque) callconv(.c) c_int {
        return callbackResult(fotone_foundation_h3_stream_data(
            @intFromPtr(of(user)),
            stream,
            @intFromPtr(data),
            len,
            flags,
            c.NGTCP2_STREAM_DATA_FLAG_FIN,
        ));
    }

    fn onAcked(_: ?*c.ngtcp2_conn, stream: i64, _: u64, len: u64, user: ?*anyopaque, _: ?*anyopaque) callconv(.c) c_int {
        return callbackResult(fotone_foundation_h3_ack_stream(@intFromPtr(of(user)), stream, len));
    }

    fn onStreamClose(_: ?*c.ngtcp2_conn, flags: u32, stream: i64, code: u64, user: ?*anyopaque, _: ?*anyopaque) callconv(.c) c_int {
        return callbackResult(fotone_foundation_h3_close_stream(
            @intFromPtr(of(user)),
            stream,
            code,
            flags,
            c.NGTCP2_STREAM_CLOSE_FLAG_APP_ERROR_CODE_SET,
            c.NGHTTP3_H3_NO_ERROR,
            c.NGHTTP3_ERR_STREAM_NOT_FOUND,
        ));
    }

    fn onStreamReset(_: ?*c.ngtcp2_conn, stream: i64, _: u64, _: u64, user: ?*anyopaque, _: ?*anyopaque) callconv(.c) c_int {
        return callbackResult(fotone_foundation_h3_shut_read(@intFromPtr(of(user)), stream));
    }

    fn onStopSending(_: ?*c.ngtcp2_conn, stream: i64, _: u64, user: ?*anyopaque, _: ?*anyopaque) callconv(.c) c_int {
        return callbackResult(fotone_foundation_h3_shut_read(@intFromPtr(of(user)), stream));
    }

    fn onMaxStreamData(_: ?*c.ngtcp2_conn, stream: i64, _: u64, user: ?*anyopaque, _: ?*anyopaque) callconv(.c) c_int {
        return callbackResult(fotone_foundation_h3_resume_stream(@intFromPtr(of(user)), stream));
    }

    fn setupQuic(self: *Conn) Error!void {
        var cb = std.mem.zeroes(c.ngtcp2_callbacks);
        cb.client_initial = c.ngtcp2_crypto_client_initial_cb;
        cb.recv_crypto_data = c.ngtcp2_crypto_recv_crypto_data_cb;
        cb.encrypt = c.ngtcp2_crypto_encrypt_cb;
        cb.decrypt = c.ngtcp2_crypto_decrypt_cb;
        cb.hp_mask = c.ngtcp2_crypto_hp_mask_cb;
        cb.recv_retry = c.ngtcp2_crypto_recv_retry_cb;
        cb.update_key = c.ngtcp2_crypto_update_key_cb;
        cb.delete_crypto_aead_ctx = c.ngtcp2_crypto_delete_crypto_aead_ctx_cb;
        cb.delete_crypto_cipher_ctx = c.ngtcp2_crypto_delete_crypto_cipher_ctx_cb;
        cb.get_path_challenge_data = c.ngtcp2_crypto_get_path_challenge_data_cb;
        cb.version_negotiation = c.ngtcp2_crypto_version_negotiation_cb;
        cb.rand = onRand;
        cb.get_new_connection_id = onNewCid;
        cb.handshake_completed = onHandshake;
        cb.extend_max_local_streams_bidi = onMoreStreams;
        cb.recv_stream_data = onStreamData;
        cb.acked_stream_data_offset = onAcked;
        cb.stream_close = onStreamClose;
        cb.stream_reset = onStreamReset;
        cb.stream_stop_sending = onStopSending;
        cb.extend_max_stream_data = onMaxStreamData;

        var settings: c.ngtcp2_settings = undefined;
        c.ngtcp2_settings_default_versioned(c.NGTCP2_SETTINGS_VERSION, &settings);
        settings.initial_ts = now();
        var params: c.ngtcp2_transport_params = undefined;
        c.ngtcp2_transport_params_default_versioned(c.NGTCP2_TRANSPORT_PARAMS_VERSION, &params);
        var policy: TransportPolicy = undefined;
        fotone_foundation_h3_defaults(&policy);
        params.initial_max_streams_uni = policy.unidirectional_streams;
        params.initial_max_stream_data_bidi_local = policy.bidirectional_data;
        params.initial_max_stream_data_uni = policy.unidirectional_data;
        params.initial_max_data = policy.connection_data;
        params.max_idle_timeout = policy.idle_timeout;

        var dcid: c.ngtcp2_cid = undefined;
        var scid: c.ngtcp2_cid = undefined;
        dcid.datalen = @intCast(policy.destination_id_length);
        random(&dcid.data[0], dcid.datalen);
        scid.datalen = @intCast(policy.source_id_length);
        random(&scid.data[0], scid.datalen);
        self.path = .{
            .local = .{ .addr = @ptrCast(&self.local), .addrlen = self.local_len },
            .remote = .{ .addr = @ptrCast(&self.remote), .addrlen = self.remote_len },
            .user_data = null,
        };
        if (c.ngtcp2_conn_client_new_versioned(&self.conn, &dcid, &scid, &self.path, c.NGTCP2_PROTO_VER_V1, c.NGTCP2_CALLBACKS_VERSION, &cb, c.NGTCP2_SETTINGS_VERSION, &settings, c.NGTCP2_TRANSPORT_PARAMS_VERSION, &params, null, self) != 0) return error.Quic;
        c.ngtcp2_conn_set_tls_native_handle(self.conn, self.session);
    }

    fn onHeader(_: ?*c.nghttp3_conn, _: i64, _: i32, name: ?*c.nghttp3_rcbuf, value: ?*c.nghttp3_rcbuf, _: u8, _: ?*anyopaque, stream_user: ?*anyopaque) callconv(.c) c_int {
        const r = req(stream_user) orelse return 0;
        const n = c.nghttp3_rcbuf_get_buf(name);
        const v = c.nghttp3_rcbuf_get_buf(value);
        r.sink.header(r.sink.ctx, n.base[0..n.len], v.base[0..v.len]);
        return 0;
    }

    fn onData(_: ?*c.nghttp3_conn, stream: i64, data: [*c]const u8, len: usize, user: ?*anyopaque, stream_user: ?*anyopaque) callconv(.c) c_int {
        of(user).consume(stream, len);
        const r = req(stream_user) orelse return 0;
        r.sink.data(r.sink.ctx, data[0..len]);
        return 0;
    }

    fn onDeferred(_: ?*c.nghttp3_conn, stream: i64, consumed: usize, user: ?*anyopaque, _: ?*anyopaque) callconv(.c) c_int {
        of(user).consume(stream, consumed);
        return 0;
    }

    fn finish(self: *Conn, r: *Request, ok: bool) void {
        fotone_foundation_stream_finish(@intFromPtr(self), @intFromPtr(r), ok);
    }

    fn onEnd(_: ?*c.nghttp3_conn, _: i64, user: ?*anyopaque, stream_user: ?*anyopaque) callconv(.c) c_int {
        const r = req(stream_user) orelse return 0;
        of(user).finish(r, true);
        return 0;
    }

    fn onH3Close(_: ?*c.nghttp3_conn, _: i64, _: u64, user: ?*anyopaque, stream_user: ?*anyopaque) callconv(.c) c_int {
        const r = req(stream_user) orelse return 0;
        of(user).finish(r, false);
        return 0;
    }

    fn onH3Acked(_: ?*c.nghttp3_conn, _: i64, _: u64, _: ?*anyopaque, _: ?*anyopaque) callconv(.c) c_int {
        return 0;
    }

    fn createHttp3(self: *Conn) bool {
        var cb = std.mem.zeroes(c.nghttp3_callbacks);
        cb.recv_header = onHeader;
        cb.recv_data = onData;
        cb.deferred_consume = onDeferred;
        cb.end_stream = onEnd;
        cb.stream_close = onH3Close;
        cb.acked_stream_data = onH3Acked;
        var settings: c.nghttp3_settings = undefined;
        c.nghttp3_settings_default_versioned(c.NGHTTP3_SETTINGS_VERSION, &settings);
        return c.nghttp3_conn_client_new_versioned(&self.h3, c.NGHTTP3_CALLBACKS_VERSION, &cb, c.NGHTTP3_SETTINGS_VERSION, &settings, c.nghttp3_mem_default(), self) == 0;
    }

    pub fn ready(self: *const Conn) bool {
        return self.h3 != null;
    }

    pub fn submit(self: *Conn, r: *Request) void {
        fotone_foundation_stream_submit(@intFromPtr(self), @intFromPtr(r));
    }

    fn submitWaiting(self: *Conn) void {
        fotone_foundation_stream_submit_waiting(@intFromPtr(self));
    }

    fn submitRequest(self: *Conn, h3: *c.nghttp3_conn, r: *Request) Error!void {
        var nva: [48]c.nghttp3_nv = undefined;
        var n: usize = 0;
        const fixed = [_][2][]const u8{
            .{ ":method", r.method },
            .{ ":scheme", "https" },
            .{ ":authority", self.host_z },
            .{ ":path", r.path },
        };
        for (fixed) |h| {
            nva[n] = nv(h[0], h[1]);
            n += 1;
        }
        var spans: [nva.len - fixed.len]routes.HeaderSpan = undefined;
        for (routes.headerSpans(r.headers, &spans)) |span| {
            const name = r.headers[@intCast(span[0])..@intCast(span[1])];
            const value = r.headers[@intCast(span[2])..@intCast(span[3])];
            nva[n] = nv(name, value);
            n += 1;
        }
        if (c.nghttp3_conn_submit_request(h3, r.stream, &nva, n, null, r) != 0) return error.Http3;
    }

    fn nv(name: []const u8, value: []const u8) c.nghttp3_nv {
        return .{ .name = @constCast(name.ptr), .namelen = name.len, .value = @constCast(value.ptr), .valuelen = value.len, .flags = c.NGHTTP3_NV_FLAG_NONE };
    }

    pub fn cancel(self: *Conn, r: *Request) void {
        fotone_foundation_stream_cancel(@intFromPtr(self), @intFromPtr(r));
    }

    pub fn flush(self: *Conn) Error!void {
        var writer: PacketWriter = .{ .conn = self };
        c.ngtcp2_path_storage_zero(&writer.path);
        writer.timestamp = now();
        return fotone_foundation_flush_packets(
            @intFromPtr(&writer),
            c.NGTCP2_ERR_STREAM_DATA_BLOCKED,
            c.NGTCP2_ERR_STREAM_SHUT_WR,
            c.NGTCP2_ERR_WRITE_MORE,
        ).check();
    }

    pub fn receive(self: *Conn) Error!void {
        var reader: PacketReader = .{ .conn = self };
        return fotone_foundation_receive_packets(
            @intFromPtr(&reader),
            c.NGTCP2_ERR_DRAINING,
            c.NGTCP2_ERR_CLOSING,
        ).check();
    }

    pub fn timeoutMs(self: *Conn, cap: u64) c_int {
        const t = now();
        const expiry = c.ngtcp2_conn_get_expiry(self.conn);
        return routes.pollTimeout(expiry, t, cap);
    }

    pub fn tick(self: *Conn, readable: bool) Error!void {
        return fotone_foundation_tick_packets(@intFromPtr(self), readable).check();
    }

    pub fn failAll(self: *Conn) void {
        fotone_foundation_stream_fail_waiting(@intFromPtr(self));
    }
};

extern fn fotone_foundation_stream_finish(usize, usize, bool) void;
extern fn fotone_foundation_stream_submit_waiting(usize) void;
extern fn fotone_foundation_stream_submit(usize, usize) void;
extern fn fotone_foundation_stream_cancel(usize, usize) void;
extern fn fotone_foundation_stream_fail_waiting(usize) void;

comptime {
    @export(&streamReady, .{ .name = "fotone_stream_ready", .visibility = .hidden });
    @export(&queueRequest, .{ .name = "fotone_stream_queue", .visibility = .hidden });
    @export(&addActive, .{ .name = "fotone_stream_add_active", .visibility = .hidden });
    @export(&dropActive, .{ .name = "fotone_stream_drop_active", .visibility = .hidden });
    @export(&waitingCount, .{ .name = "fotone_stream_waiting_count", .visibility = .hidden });
    @export(&waitingRequest, .{ .name = "fotone_stream_waiting", .visibility = .hidden });
    @export(&removeWaiting, .{ .name = "fotone_stream_remove_waiting", .visibility = .hidden });
    @export(&clearWaiting, .{ .name = "fotone_stream_clear_waiting", .visibility = .hidden });
    @export(&openStream, .{ .name = "fotone_stream_open", .visibility = .hidden });
    @export(&sendRequest, .{ .name = "fotone_stream_send", .visibility = .hidden });
    @export(&finished, .{ .name = "fotone_stream_finished", .visibility = .hidden });
    @export(&markFinished, .{ .name = "fotone_stream_mark_finished", .visibility = .hidden });
    @export(&detachStream, .{ .name = "fotone_stream_detach", .visibility = .hidden });
    @export(&shutdownStream, .{ .name = "fotone_stream_shutdown", .visibility = .hidden });
    @export(&notifyDone, .{ .name = "fotone_stream_notify_done", .visibility = .hidden });
    @export(&markBroken, .{ .name = "fotone_stream_mark_broken", .visibility = .hidden });
}

fn connection(handle: usize) *Conn {
    return @ptrFromInt(handle);
}

fn requestFrom(handle: usize) *Request {
    return @ptrFromInt(handle);
}

fn streamReady(handle: usize) callconv(.c) bool {
    return connection(handle).ready();
}

fn queueRequest(handle: usize, request: usize) callconv(.c) bool {
    const conn = connection(handle);
    conn.waiting.append(conn.gpa, requestFrom(request)) catch return false;
    return true;
}

fn addActive(handle: usize) callconv(.c) void {
    connection(handle).active += 1;
}

fn dropActive(handle: usize) callconv(.c) void {
    connection(handle).active -= 1;
}

fn waitingCount(handle: usize) callconv(.c) usize {
    return connection(handle).waiting.items.len;
}

fn waitingRequest(handle: usize, index: usize) callconv(.c) usize {
    return @intFromPtr(connection(handle).waiting.items[index]);
}

fn removeWaiting(handle: usize, index: usize) callconv(.c) void {
    _ = connection(handle).waiting.orderedRemove(index);
}

fn clearWaiting(handle: usize) callconv(.c) void {
    connection(handle).waiting.clearRetainingCapacity();
}

fn openStream(handle: usize, request: usize) callconv(.c) bool {
    const r = requestFrom(request);
    return c.ngtcp2_conn_open_bidi_stream(connection(handle).conn, &r.stream, r) == 0;
}

fn sendRequest(handle: usize, request: usize) callconv(.c) bool {
    const conn = connection(handle);
    conn.submitRequest(conn.h3.?, requestFrom(request)) catch return false;
    return true;
}

fn finished(request: usize) callconv(.c) bool {
    return requestFrom(request).finished;
}

fn markFinished(request: usize) callconv(.c) void {
    requestFrom(request).finished = true;
}

fn detachStream(handle: usize, request: usize) callconv(.c) void {
    if (connection(handle).h3) |http3| _ = c.nghttp3_conn_set_stream_user_data(http3, requestFrom(request).stream, null);
}

fn shutdownStream(handle: usize, request: usize) callconv(.c) void {
    _ = c.ngtcp2_conn_shutdown_stream(connection(handle).conn, 0, requestFrom(request).stream, c.NGHTTP3_H3_REQUEST_CANCELLED);
}

fn notifyDone(request: usize, ok: bool) callconv(.c) void {
    const r = requestFrom(request);
    r.sink.done(r.sink.ctx, ok);
}

fn markBroken(handle: usize) callconv(.c) void {
    connection(handle).broken = true;
}

const PacketWriter = struct {
    conn: *Conn,
    buffer: [1452]u8 = undefined,
    path: c.ngtcp2_path_storage = undefined,
    info: c.ngtcp2_pkt_info = undefined,
    timestamp: u64 = 0,
    stream: i64 = -1,
    fin: c_int = 0,
    vec: [16]c.nghttp3_vec = undefined,
    count: isize = 0,
    written: isize = -1,
};

const PacketReader = struct {
    conn: *Conn,
    buffer: [65536]u8 = undefined,
};

const ConnectionResult = enum(u32) {
    success,
    quic,
    http3,
    closed,
    timeout,
    resolve,
    socket,
    tls,

    fn check(self: ConnectionResult) Error!void {
        return switch (self) {
            .success => {},
            .quic => error.Quic,
            .http3 => error.Http3,
            .closed => error.Closed,
            .timeout => error.Timeout,
            .resolve => error.Resolve,
            .socket => error.Socket,
            .tls => error.Tls,
        };
    }

    fn from(err: Error) ConnectionResult {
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

extern fn fotone_foundation_flush_packets(usize, i64, i64, i64) ConnectionResult;
extern fn fotone_foundation_receive_packets(usize, i32, i32) ConnectionResult;
extern fn fotone_foundation_tick_packets(usize, bool) ConnectionResult;
extern fn fotone_foundation_fetch_packets(usize, u64) ConnectionResult;

comptime {
    @export(&preparePacket, .{ .name = "fotone_packet_prepare", .visibility = .hidden });
    @export(&writePacket, .{ .name = "fotone_packet_write", .visibility = .hidden });
    @export(&blockStream, .{ .name = "fotone_packet_block", .visibility = .hidden });
    @export(&shutStream, .{ .name = "fotone_packet_shut", .visibility = .hidden });
    @export(&hasOffset, .{ .name = "fotone_packet_has_offset", .visibility = .hidden });
    @export(&advanceOffset, .{ .name = "fotone_packet_advance_offset", .visibility = .hidden });
    @export(&sendPacket, .{ .name = "fotone_packet_send", .visibility = .hidden });
    @export(&receivePacket, .{ .name = "fotone_packet_receive", .visibility = .hidden });
    @export(&ingestPacket, .{ .name = "fotone_packet_ingest", .visibility = .hidden });
    @export(&flushConnection, .{ .name = "fotone_packet_flush_connection", .visibility = .hidden });
    @export(&receiveConnection, .{ .name = "fotone_packet_receive_connection", .visibility = .hidden });
    @export(&connectionExpiry, .{ .name = "fotone_packet_connection_expiry", .visibility = .hidden });
    @export(&packetClock, .{ .name = "fotone_packet_clock", .visibility = .hidden });
    @export(&handleExpiry, .{ .name = "fotone_packet_handle_expiry", .visibility = .hidden });
    @export(&hasRequests, .{ .name = "fotone_packet_has_requests", .visibility = .hidden });
    @export(&pollConnection, .{ .name = "fotone_packet_poll_connection", .visibility = .hidden });
}

fn writerFrom(handle: usize) *PacketWriter {
    return @ptrFromInt(handle);
}

fn readerFrom(handle: usize) *PacketReader {
    return @ptrFromInt(handle);
}

fn preparePacket(handle: usize) callconv(.c) bool {
    const writer = writerFrom(handle);
    writer.stream = -1;
    writer.fin = 0;
    writer.count = 0;
    if (writer.conn.h3) |http3| {
        if (c.ngtcp2_conn_get_max_data_left(writer.conn.conn) > 0) {
            writer.count = c.nghttp3_conn_writev_stream(http3, &writer.stream, &writer.fin, &writer.vec, writer.vec.len);
        }
    }
    return writer.count >= 0;
}

fn writePacket(handle: usize) callconv(.c) i64 {
    const writer = writerFrom(handle);
    var flags: u32 = c.NGTCP2_WRITE_STREAM_FLAG_MORE;
    if (writer.fin != 0) flags |= c.NGTCP2_WRITE_STREAM_FLAG_FIN;
    writer.written = -1;
    return c.ngtcp2_conn_writev_stream_versioned(writer.conn.conn, &writer.path.path, c.NGTCP2_PKT_INFO_VERSION, &writer.info, &writer.buffer, writer.buffer.len, &writer.written, flags, writer.stream, @ptrCast(&writer.vec), @intCast(writer.count), writer.timestamp);
}

fn blockStream(handle: usize) callconv(.c) void {
    const writer = writerFrom(handle);
    c.nghttp3_conn_block_stream(writer.conn.h3, writer.stream);
}

fn shutStream(handle: usize) callconv(.c) void {
    const writer = writerFrom(handle);
    c.nghttp3_conn_shutdown_stream_write(writer.conn.h3, writer.stream);
}

fn hasOffset(handle: usize) callconv(.c) bool {
    const writer = writerFrom(handle);
    return writer.written >= 0 and writer.conn.h3 != null;
}

fn advanceOffset(handle: usize) callconv(.c) bool {
    const writer = writerFrom(handle);
    return c.nghttp3_conn_add_write_offset(writer.conn.h3, writer.stream, @intCast(writer.written)) == 0;
}

fn sendPacket(handle: usize, size: i64) callconv(.c) void {
    const writer = writerFrom(handle);
    _ = c.send(writer.conn.fd, &writer.buffer, @intCast(size), 0);
}

fn receivePacket(handle: usize) callconv(.c) i64 {
    const reader = readerFrom(handle);
    return c.recv(reader.conn.fd, &reader.buffer, reader.buffer.len, 0);
}

fn ingestPacket(handle: usize, size: i64) callconv(.c) i32 {
    const reader = readerFrom(handle);
    const conn = reader.conn;
    var info = std.mem.zeroes(c.ngtcp2_pkt_info);
    return c.ngtcp2_conn_read_pkt_versioned(conn.conn, &conn.path, c.NGTCP2_PKT_INFO_VERSION, &info, &reader.buffer, @intCast(size), now());
}

fn flushConnection(handle: usize) callconv(.c) ConnectionResult {
    connection(handle).flush() catch |err| return .from(err);
    return .success;
}

fn receiveConnection(handle: usize) callconv(.c) ConnectionResult {
    connection(handle).receive() catch |err| return .from(err);
    return .success;
}

fn connectionExpiry(handle: usize) callconv(.c) u64 {
    return c.ngtcp2_conn_get_expiry(connection(handle).conn);
}

fn packetClock() callconv(.c) u64 {
    return now();
}

fn handleExpiry(handle: usize, timestamp: u64) callconv(.c) bool {
    return c.ngtcp2_conn_handle_expiry(connection(handle).conn, timestamp) == 0;
}

fn hasRequests(handle: usize) callconv(.c) bool {
    return connection(handle).active > 0;
}

fn pollConnection(handle: usize) callconv(.c) bool {
    const conn = connection(handle);
    var pfd = c.struct_pollfd{ .fd = conn.fd, .events = c.POLLIN, .revents = 0 };
    return c.poll(&pfd, 1, conn.timeoutMs(200)) > 0;
}

extern fn fotone_foundation_conn_initialize(usize) ConnectionResult;
extern fn fotone_foundation_conn_close(usize) void;

comptime {
    @export(&lookupAddresses, .{ .name = "fotone_conn_lookup_addresses", .visibility = .hidden });
    @export(&freeAddresses, .{ .name = "fotone_conn_free_addresses", .visibility = .hidden });
    @export(&nextAddress, .{ .name = "fotone_conn_next_address", .visibility = .hidden });
    @export(&openSocket, .{ .name = "fotone_conn_open_socket", .visibility = .hidden });
    @export(&connectSocket, .{ .name = "fotone_conn_connect_socket", .visibility = .hidden });
    @export(&adoptSocket, .{ .name = "fotone_conn_adopt_socket", .visibility = .hidden });
    @export(&closeSocket, .{ .name = "fotone_conn_close_socket", .visibility = .hidden });
    @export(&createCredentials, .{ .name = "fotone_conn_create_credentials", .visibility = .hidden });
    @export(&loadSystemTrust, .{ .name = "fotone_conn_load_system_trust", .visibility = .hidden });
    @export(&createSession, .{ .name = "fotone_conn_create_session", .visibility = .hidden });
    @export(&configureSession, .{ .name = "fotone_conn_configure_session", .visibility = .hidden });
    @export(&setPriority, .{ .name = "fotone_conn_set_priority", .visibility = .hidden });
    @export(&attachCredentials, .{ .name = "fotone_conn_attach_credentials", .visibility = .hidden });
    @export(&setProtocol, .{ .name = "fotone_conn_set_protocol", .visibility = .hidden });
    @export(&setServerName, .{ .name = "fotone_conn_set_server_name", .visibility = .hidden });
    @export(&verifyServer, .{ .name = "fotone_conn_verify_server", .visibility = .hidden });
    @export(&createQuic, .{ .name = "fotone_conn_create_quic", .visibility = .hidden });
    @export(&releaseWaiting, .{ .name = "fotone_conn_release_waiting", .visibility = .hidden });
    @export(&releaseHttp3, .{ .name = "fotone_conn_release_http3", .visibility = .hidden });
    @export(&releaseQuic, .{ .name = "fotone_conn_release_quic", .visibility = .hidden });
    @export(&releaseSession, .{ .name = "fotone_conn_release_session", .visibility = .hidden });
    @export(&releaseCredentials, .{ .name = "fotone_conn_release_credentials", .visibility = .hidden });
    @export(&releaseSocket, .{ .name = "fotone_conn_release_socket", .visibility = .hidden });
    @export(&releaseConnection, .{ .name = "fotone_conn_release_connection", .visibility = .hidden });
}

fn lookupAddresses(handle: usize, head: *usize) callconv(.c) bool {
    const conn = connection(handle);
    var hints = std.mem.zeroes(c.struct_addrinfo);
    hints.ai_socktype = c.SOCK_DGRAM;
    var port_buf: [8]u8 = undefined;
    const port = std.fmt.bufPrintZ(&port_buf, "{d}", .{conn.port}) catch return false;
    var res: ?*c.struct_addrinfo = null;
    if (c.getaddrinfo(conn.host_z.ptr, port.ptr, &hints, &res) != 0) return false;
    head.* = @intFromPtr(res);
    return true;
}

fn freeAddresses(handle: usize) callconv(.c) void {
    c.freeaddrinfo(@as([*c]c.struct_addrinfo, @ptrFromInt(handle)));
}

fn addressFrom(handle: usize) *const c.struct_addrinfo {
    return @ptrFromInt(handle);
}

fn nextAddress(handle: usize) callconv(.c) usize {
    return @intFromPtr(addressFrom(handle).ai_next);
}

fn openSocket(handle: usize) callconv(.c) c_int {
    const address = addressFrom(handle);
    return c.socket(address.ai_family, address.ai_socktype | c.SOCK_NONBLOCK | c.SOCK_CLOEXEC, address.ai_protocol);
}

fn connectSocket(fd: c_int, handle: usize) callconv(.c) bool {
    const address = addressFrom(handle);
    return c.connect(fd, address.ai_addr, address.ai_addrlen) == 0;
}

fn adoptSocket(handle: usize, fd: c_int, candidate: usize) callconv(.c) bool {
    const conn = connection(handle);
    const address = addressFrom(candidate);
    conn.fd = fd;
    @memcpy(@as([*]u8, @ptrCast(&conn.remote))[0..address.ai_addrlen], @as([*]const u8, @ptrCast(address.ai_addr))[0..address.ai_addrlen]);
    conn.remote_len = address.ai_addrlen;
    return c.getsockname(fd, @ptrCast(&conn.local), &conn.local_len) == 0;
}

fn closeSocket(fd: c_int) callconv(.c) void {
    _ = c.close(fd);
}

fn createCredentials(handle: usize) callconv(.c) bool {
    return c.gnutls_certificate_allocate_credentials(&connection(handle).cred) == 0;
}

fn loadSystemTrust(handle: usize) callconv(.c) bool {
    return c.gnutls_certificate_set_x509_system_trust(connection(handle).cred) >= 0;
}

fn createSession(handle: usize) callconv(.c) bool {
    return c.gnutls_init(&connection(handle).session, c.GNUTLS_CLIENT | c.GNUTLS_ENABLE_EARLY_DATA | c.GNUTLS_NO_END_OF_EARLY_DATA) == 0;
}

fn configureSession(handle: usize) callconv(.c) bool {
    return c.ngtcp2_crypto_gnutls_configure_client_session(connection(handle).session) == 0;
}

fn setPriority(handle: usize, priority: *const routes.String) callconv(.c) bool {
    var buffer: [256]u8 = undefined;
    const value = std.fmt.bufPrintZ(&buffer, "{s}", .{priority.data[0..priority.length]}) catch return false;
    return c.gnutls_priority_set_direct(connection(handle).session, value.ptr, null) == 0;
}

fn attachCredentials(handle: usize) callconv(.c) bool {
    const conn = connection(handle);
    conn.ref = .{ .get_conn = Conn.getConn, .user_data = conn };
    c.gnutls_session_set_ptr(conn.session, &conn.ref);
    return c.gnutls_credentials_set(conn.session, c.GNUTLS_CRD_CERTIFICATE, conn.cred) == 0;
}

fn setProtocol(handle: usize, protocol: *const routes.String) callconv(.c) bool {
    var alpn = c.gnutls_datum_t{ .data = @constCast(protocol.data), .size = @intCast(protocol.length) };
    return c.gnutls_alpn_set_protocols(connection(handle).session, &alpn, 1, c.GNUTLS_ALPN_MANDATORY) == 0;
}

fn setServerName(handle: usize) callconv(.c) bool {
    const conn = connection(handle);
    return c.gnutls_server_name_set(conn.session, c.GNUTLS_NAME_DNS, conn.host_z.ptr, conn.host_z.len) == 0;
}

fn verifyServer(handle: usize) callconv(.c) void {
    const conn = connection(handle);
    c.gnutls_session_set_verify_cert(conn.session, conn.host_z.ptr, 0);
}

fn createQuic(handle: usize) callconv(.c) bool {
    connection(handle).setupQuic() catch return false;
    return true;
}

fn releaseWaiting(handle: usize) callconv(.c) void {
    const conn = connection(handle);
    conn.waiting.deinit(conn.gpa);
}

fn releaseHttp3(handle: usize) callconv(.c) void {
    if (connection(handle).h3) |http3| c.nghttp3_conn_del(http3);
}

fn releaseQuic(handle: usize) callconv(.c) void {
    if (connection(handle).conn) |quic| c.ngtcp2_conn_del(quic);
}

fn releaseSession(handle: usize) callconv(.c) void {
    const session = connection(handle).session;
    if (session != null) c.gnutls_deinit(session);
}

fn releaseCredentials(handle: usize) callconv(.c) void {
    const cred = connection(handle).cred;
    if (cred != null) c.gnutls_certificate_free_credentials(cred);
}

fn releaseSocket(handle: usize) callconv(.c) void {
    const fd = connection(handle).fd;
    if (fd >= 0) closeSocket(fd);
}

fn releaseConnection(handle: usize) callconv(.c) void {
    const conn = connection(handle);
    conn.gpa.free(conn.host_z);
    conn.gpa.destroy(conn);
}

const TransportPolicy = extern struct {
    unidirectional_streams: u64,
    bidirectional_data: u64,
    unidirectional_data: u64,
    connection_data: u64,
    idle_timeout: u64,
    destination_id_length: u64,
    source_id_length: u64,
};

extern fn fotone_foundation_h3_handshake(usize) bool;
extern fn fotone_foundation_h3_stream_data(usize, i64, usize, usize, u32, u32) bool;
extern fn fotone_foundation_h3_ack_stream(usize, i64, u64) bool;
extern fn fotone_foundation_h3_close_stream(usize, i64, u64, u32, u32, u64, i32) bool;
extern fn fotone_foundation_h3_shut_read(usize, i64) bool;
extern fn fotone_foundation_h3_resume_stream(usize, i64) bool;
extern fn fotone_foundation_h3_defaults(*TransportPolicy) void;

comptime {
    @export(&handshakeStart, .{ .name = "fotone_h3_handshake_start", .visibility = .hidden });
    @export(&setHandshakeTime, .{ .name = "fotone_h3_set_handshake_time", .visibility = .hidden });
    @export(&createHttp3, .{ .name = "fotone_stream_create_http3", .visibility = .hidden });
    @export(&openControl, .{ .name = "fotone_stream_open_control", .visibility = .hidden });
    @export(&bindControl, .{ .name = "fotone_stream_bind_control", .visibility = .hidden });
    @export(&bindQpacks, .{ .name = "fotone_stream_bind_qpack", .visibility = .hidden });
    @export(&readStream, .{ .name = "fotone_stream_read", .visibility = .hidden });
    @export(&growCredit, .{ .name = "fotone_stream_grow_credit", .visibility = .hidden });
    @export(&acknowledge, .{ .name = "fotone_stream_acknowledge", .visibility = .hidden });
    @export(&closeStream, .{ .name = "fotone_stream_close", .visibility = .hidden });
    @export(&shutRead, .{ .name = "fotone_stream_shut_read", .visibility = .hidden });
    @export(&resumeStream, .{ .name = "fotone_stream_resume", .visibility = .hidden });
}

fn callbackResult(ok: bool) c_int {
    return if (ok) 0 else c.NGTCP2_ERR_CALLBACK_FAILURE;
}

fn handshakeStart(handle: usize) callconv(.c) u64 {
    return connection(handle).start;
}

fn setHandshakeTime(handle: usize, duration: u64) callconv(.c) void {
    connection(handle).handshake_ns = duration;
}

fn createHttp3(handle: usize) callconv(.c) bool {
    return connection(handle).createHttp3();
}

fn openControl(handle: usize, stream: *i64) callconv(.c) bool {
    return c.ngtcp2_conn_open_uni_stream(connection(handle).conn, stream, null) == 0;
}

fn bindControl(handle: usize, stream: i64) callconv(.c) bool {
    return c.nghttp3_conn_bind_control_stream(connection(handle).h3, stream) == 0;
}

fn bindQpacks(handle: usize, encoder: i64, decoder: i64) callconv(.c) bool {
    return c.nghttp3_conn_bind_qpack_streams(connection(handle).h3, encoder, decoder) == 0;
}

fn readStream(handle: usize, stream: i64, pointer: usize, size: usize, fin: bool) callconv(.c) i64 {
    const data: [*c]const u8 = @ptrFromInt(pointer);
    return c.nghttp3_conn_read_stream(connection(handle).h3, stream, data, size, @intFromBool(fin));
}

fn growCredit(handle: usize, stream: i64, size: u64) callconv(.c) void {
    connection(handle).consume(stream, @intCast(size));
}

fn acknowledge(handle: usize, stream: i64, size: u64) callconv(.c) bool {
    return c.nghttp3_conn_add_ack_offset(connection(handle).h3, stream, size) == 0;
}

fn closeStream(handle: usize, stream: i64, code: u64) callconv(.c) i32 {
    return c.nghttp3_conn_close_stream(connection(handle).h3, stream, code);
}

fn shutRead(handle: usize, stream: i64) callconv(.c) bool {
    return c.nghttp3_conn_shutdown_stream_read(connection(handle).h3, stream) == 0;
}

fn resumeStream(handle: usize, stream: i64) callconv(.c) bool {
    return c.nghttp3_conn_unblock_stream(connection(handle).h3, stream) == 0;
}

pub const Response = struct {
    status: u16 = 0,
    body: std.ArrayList(u8) = .empty,
    gpa: std.mem.Allocator,
    finished: bool = false,
    ok: bool = false,

    fn of(ctx: ?*anyopaque) *Response {
        return @ptrCast(@alignCast(ctx.?));
    }

    fn header(ctx: ?*anyopaque, name: []const u8, value: []const u8) void {
        const self = of(ctx);
        self.status = routes.responseStatus(name, value, self.status);
    }

    fn data(ctx: ?*anyopaque, bytes: []const u8) void {
        const self = of(ctx);
        self.body.appendSlice(self.gpa, bytes) catch {};
    }

    fn done(ctx: ?*anyopaque, ok: bool) void {
        of(ctx).finished = true;
        of(ctx).ok = ok;
    }

    pub fn sink(self: *Response) Sink {
        return .{ .ctx = self, .header = header, .data = data, .done = done };
    }
};

pub fn fetch(conn: *Conn, requests: []Request, timeout_ns: u64) Error!void {
    for (requests) |*r| conn.submit(r);
    return fotone_foundation_fetch_packets(@intFromPtr(conn), timeout_ns).check();
}

const String = routes.String;

const Batch = struct {
    arena: std.heap.ArenaAllocator,
    conn: *Conn,
    requests: []Request = &.{},
    responses: []Response = &.{},

    fn from(handle: usize) *Batch {
        return @ptrFromInt(handle);
    }
};

const out_of_memory: u32 = 10;

fn openBatch(raw: *const String, start: u64, end: u64, port: u16, out: *usize) callconv(.c) u32 {
    const allocator = std.heap.c_allocator;
    const batch = allocator.create(Batch) catch return out_of_memory;
    batch.arena = std.heap.ArenaAllocator.init(allocator);
    const conn = Conn.open(batch.arena.allocator(), raw.data[@intCast(start)..@intCast(end)], port) catch |err| {
        batch.arena.deinit();
        allocator.destroy(batch);
        return @intFromEnum(ConnectionResult.from(err));
    };
    batch.conn = conn;
    batch.requests = &.{};
    batch.responses = &.{};
    out.* = @intFromPtr(batch);
    return 0;
}

fn allocateBatch(handle: usize, count: usize) callconv(.c) u32 {
    const batch = Batch.from(handle);
    const allocator = batch.arena.allocator();
    batch.responses = allocator.alloc(Response, count) catch return out_of_memory;
    batch.requests = allocator.alloc(Request, count) catch return out_of_memory;
    return 0;
}

fn bindBatchRequest(handle: usize, index: usize, path: *const String, offset: u64, verb: *const String, headers: *const String) callconv(.c) void {
    const batch = Batch.from(handle);
    const response = &batch.responses[index];
    response.* = .{ .gpa = batch.arena.allocator() };
    batch.requests[index] = .{
        .method = verb.data[0..verb.length],
        .path = path.data[@intCast(offset)..path.length],
        .headers = headers.data[0..headers.length],
        .sink = response.sink(),
    };
}

fn fetchBatch(handle: usize, wait: u64) callconv(.c) u32 {
    const batch = Batch.from(handle);
    fetch(batch.conn, batch.requests, wait) catch |err| return @intFromEnum(ConnectionResult.from(err));
    return 0;
}

fn batchStatus(handle: usize, index: usize) callconv(.c) u16 {
    return Batch.from(handle).responses[index].status;
}

fn batchOk(handle: usize, index: usize) callconv(.c) bool {
    return Batch.from(handle).responses[index].ok;
}

fn batchBytes(handle: usize, index: usize) callconv(.c) usize {
    return Batch.from(handle).responses[index].body.items.len;
}

fn batchHandshake(handle: usize) callconv(.c) u64 {
    return Batch.from(handle).conn.handshake_ns;
}

fn batchClock() callconv(.c) u64 {
    return now();
}

fn closeBatch(handle: usize) callconv(.c) void {
    const batch = Batch.from(handle);
    batch.conn.close();
    batch.arena.deinit();
    std.heap.c_allocator.destroy(batch);
}

comptime {
    @export(&openBatch, .{ .name = "fotone_h3_batch_open", .visibility = .hidden });
    @export(&allocateBatch, .{ .name = "fotone_h3_batch_allocate", .visibility = .hidden });
    @export(&bindBatchRequest, .{ .name = "fotone_h3_batch_bind", .visibility = .hidden });
    @export(&fetchBatch, .{ .name = "fotone_h3_batch_fetch", .visibility = .hidden });
    @export(&batchStatus, .{ .name = "fotone_h3_batch_status", .visibility = .hidden });
    @export(&batchOk, .{ .name = "fotone_h3_batch_ok", .visibility = .hidden });
    @export(&batchBytes, .{ .name = "fotone_h3_batch_bytes", .visibility = .hidden });
    @export(&batchHandshake, .{ .name = "fotone_h3_batch_handshake", .visibility = .hidden });
    @export(&batchClock, .{ .name = "fotone_h3_batch_clock", .visibility = .hidden });
    @export(&closeBatch, .{ .name = "fotone_h3_batch_close", .visibility = .hidden });
}

test "urls split into host, port and path" {
    const u = parseUrl("https://teams.microsoft.com/v2/").?;
    try std.testing.expectEqualStrings("teams.microsoft.com", u.host);
    try std.testing.expectEqual(@as(u16, 443), u.port);
    try std.testing.expectEqualStrings("/v2/", u.path);
    const p = parseUrl("https://localhost:4433").?;
    try std.testing.expectEqual(@as(u16, 4433), p.port);
    try std.testing.expectEqualStrings("/", p.path);
    try std.testing.expect(parseUrl("http://example.com/") == null);
}

test "alt-svc picks the same-host h3 entry" {
    const a = parseAltSvc("h3=\":443\"; ma=2592000,h3-29=\":443\"; ma=2592000").?;
    try std.testing.expectEqual(@as(u16, 443), a.port);
    try std.testing.expectEqual(@as(u32, 2592000), a.max_age);
    const b = parseAltSvc("h2=\"alt.example.com:443\", h3=\":8443\"").?;
    try std.testing.expectEqual(@as(u16, 8443), b.port);
    try std.testing.expectEqual(@as(u32, 86400), b.max_age);
    try std.testing.expect(parseAltSvc("h3=\"other.example.com:443\"") == null);
    try std.testing.expect(parseAltSvc("clear") == null);
}
