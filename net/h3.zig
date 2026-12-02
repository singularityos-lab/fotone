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

extern fn fotone_transport_clock() u64;

pub fn now() u64 {
    return fotone_transport_clock();
}

pub const Sink = struct {
    ctx: ?*anyopaque,
    header: *const fn (?*anyopaque, []const u8, []const u8) void,
    data: *const fn (?*anyopaque, []const u8) void,
    done: *const fn (?*anyopaque, bool) void,
};

const RequestState = extern struct {
    id: i64 = -1,
    finished: bool = false,
};

pub const Request = struct {
    method: []const u8,
    path: []const u8,
    headers: []const u8,
    sink: Sink,
    state: RequestState = .{},
};

comptime {
    std.debug.assert(std.atomic.cache_line / @sizeOf(usize) == 16);
}

comptime {
    std.debug.assert(c.CLOCK_MONOTONIC == 1 and c.POLLIN == 1);
    std.debug.assert(@sizeOf(c.struct_timespec) == 16);
    std.debug.assert(@offsetOf(c.struct_timespec, "tv_nsec") == 8);
    std.debug.assert(@sizeOf(c.struct_pollfd) == 8);
    std.debug.assert(@offsetOf(c.struct_pollfd, "events") == 4);
    std.debug.assert(@offsetOf(c.struct_pollfd, "revents") == 6);
}

const StreamState = extern struct {
    waiting: ?[*]usize = null,
    count: usize = 0,
    capacity: usize = 0,
    active: usize = 0,
    broken: bool = false,
};

const TlsState = extern struct {
    cred: extern struct { value: c.gnutls_certificate_credentials_t = null } = .{},
    session: extern struct { value: c.gnutls_session_t = null } = .{},
    name: [*]const u8 = "",
    length: usize = 0,
};

comptime {
    std.debug.assert(c.GNUTLS_CLIENT == 2);
    std.debug.assert(c.GNUTLS_ENABLE_EARLY_DATA == 1048576);
    std.debug.assert(c.GNUTLS_NO_END_OF_EARLY_DATA == 4194304);
    std.debug.assert(c.GNUTLS_CRD_CERTIFICATE == 1);
    std.debug.assert(c.GNUTLS_NAME_DNS == 1);
    std.debug.assert(c.GNUTLS_ALPN_MANDATORY == 1);
    std.debug.assert(@offsetOf(c.gnutls_datum_t, "data") == 0);
    std.debug.assert(@offsetOf(c.gnutls_datum_t, "size") == 8);
    std.debug.assert(@sizeOf(c.gnutls_datum_t) == 16);
}

const SocketState = extern struct {
    fd: c_int = -1,
    local_len: c.socklen_t = @sizeOf(c.struct_sockaddr_storage),
    remote_len: c.socklen_t = 0,
    local: *c.struct_sockaddr_storage,
    remote: *c.struct_sockaddr_storage,
    port: u16,
};

comptime {
    std.debug.assert(c.SOCK_DGRAM == 2);
    std.debug.assert(c.SOCK_NONBLOCK == 2048 and c.SOCK_CLOEXEC == 524288);
    std.debug.assert(@sizeOf(c.socklen_t) == 4);
    std.debug.assert(@sizeOf(c.struct_sockaddr_storage) == 128);
    std.debug.assert(@offsetOf(c.struct_addrinfo, "ai_flags") == 0);
    std.debug.assert(@offsetOf(c.struct_addrinfo, "ai_family") == 4);
    std.debug.assert(@offsetOf(c.struct_addrinfo, "ai_socktype") == 8);
    std.debug.assert(@offsetOf(c.struct_addrinfo, "ai_protocol") == 12);
    std.debug.assert(@offsetOf(c.struct_addrinfo, "ai_addrlen") == 16);
    std.debug.assert(@offsetOf(c.struct_addrinfo, "ai_addr") == 24);
    std.debug.assert(@offsetOf(c.struct_addrinfo, "ai_canonname") == 32);
    std.debug.assert(@offsetOf(c.struct_addrinfo, "ai_next") == 40);
    std.debug.assert(@sizeOf(c.struct_addrinfo) == 48);
}

pub const Conn = struct {
    gpa: std.mem.Allocator,
    host_z: [:0]u8,
    socket: SocketState,
    local: c.struct_sockaddr_storage = undefined,
    remote: c.struct_sockaddr_storage = undefined,
    path: c.ngtcp2_path = undefined,
    conn: ?*c.ngtcp2_conn = null,
    h3: ?*c.nghttp3_conn = null,
    tls: TlsState = .{},
    ref: c.ngtcp2_crypto_conn_ref = undefined,
    streams: StreamState = .{},
    start: u64 = 0,
    handshake_ns: u64 = 0,

    pub fn open(gpa: std.mem.Allocator, host: []const u8, port: u16) Error!*Conn {
        var handle: usize = undefined;
        try fotone_foundation_conn_open(&gpa, host.ptr, host.len, port, &handle).check();
        return connection(handle);
    }

    pub fn close(self: *Conn) void {
        fotone_foundation_conn_close(@intFromPtr(self));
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
        cb.rand = fotone_quic_random;
        cb.get_new_connection_id = fotone_quic_new_cid;
        cb.handshake_completed = fotone_quic_handshake;
        cb.extend_max_local_streams_bidi = fotone_quic_more_streams;
        cb.recv_stream_data = fotone_quic_stream_data;
        cb.acked_stream_data_offset = fotone_quic_acked;
        cb.stream_close = fotone_quic_stream_close;
        cb.stream_reset = fotone_quic_stream_reset;
        cb.stream_stop_sending = fotone_quic_stop_sending;
        cb.extend_max_stream_data = fotone_quic_credit;

        var settings: c.ngtcp2_settings = undefined;
        var params: c.ngtcp2_transport_params = undefined;
        var dcid: c.ngtcp2_cid = undefined;
        var scid: c.ngtcp2_cid = undefined;
        var input = QuicSetup{
            .conn = @intFromPtr(self), .user = self, .output = &self.conn,
            .dcid = &dcid, .scid = &scid, .path = &self.path,
            .callbacks = &cb, .settings = &settings, .params = &params,
            .protocol_version = c.NGTCP2_PROTO_VER_V1,
            .callbacks_version = c.NGTCP2_CALLBACKS_VERSION,
            .settings_version = c.NGTCP2_SETTINGS_VERSION,
            .params_version = c.NGTCP2_TRANSPORT_PARAMS_VERSION,
        };
        if (!fotone_quic_create(&input)) return error.Quic;
    }

    fn createHttp3(self: *Conn) bool {
        var cb = std.mem.zeroes(c.nghttp3_callbacks);
        cb.recv_header = fotone_h3_callback_header;
        cb.recv_data = fotone_h3_callback_data;
        cb.deferred_consume = fotone_h3_callback_deferred;
        cb.end_stream = fotone_h3_callback_end;
        cb.stream_close = fotone_h3_callback_close;
        cb.acked_stream_data = fotone_h3_callback_acked;
        var settings: c.nghttp3_settings = undefined;
        var input = Http3Setup{
            .user = self, .output = &self.h3, .callbacks = &cb, .settings = &settings,
            .callbacks_version = c.NGHTTP3_CALLBACKS_VERSION,
            .settings_version = c.NGHTTP3_SETTINGS_VERSION,
        };
        return fotone_http3_create(&input);
    }

    pub fn ready(self: *const Conn) bool {
        return self.h3 != null;
    }

    pub fn submit(self: *Conn, r: *Request) void {
        fotone_foundation_stream_submit(@intFromPtr(self), @intFromPtr(r));
    }

    pub fn cancel(self: *Conn, r: *Request) void {
        fotone_foundation_stream_cancel(@intFromPtr(self), @intFromPtr(r));
    }

    pub fn flush(self: *Conn) Error!void {
        var packet: [1452]u8 = undefined;
        var path: c.ngtcp2_path_storage = undefined;
        var info: c.ngtcp2_pkt_info = undefined;
        var vectors: [16]c.nghttp3_vec = undefined;
        c.ngtcp2_path_storage_zero(&path);
        var writer = PacketWriter{
            .quic = self.conn, .http3 = self.h3, .path = &path.path, .info = &info,
            .version = c.NGTCP2_PKT_INFO_VERSION, .data = &packet, .capacity = packet.len,
            .vectors = &vectors, .vector_capacity = vectors.len, .timestamp = now(),
            .more_flag = c.NGTCP2_WRITE_STREAM_FLAG_MORE,
            .fin_flag = c.NGTCP2_WRITE_STREAM_FLAG_FIN,
        };
        return fotone_foundation_flush_packets(
            &writer,
            self.socket.fd,
            c.NGTCP2_ERR_STREAM_DATA_BLOCKED,
            c.NGTCP2_ERR_STREAM_SHUT_WR,
            c.NGTCP2_ERR_WRITE_MORE,
        ).check();
    }

    pub fn receive(self: *Conn) Error!void {
        var packet: [65536]u8 = undefined;
        const info = std.mem.zeroes(c.ngtcp2_pkt_info);
        var reader = PacketReader{
            .quic = self.conn, .path = &self.path, .info = &info,
            .version = c.NGTCP2_PKT_INFO_VERSION,
        };
        return fotone_foundation_receive_packets(
            &reader,
            self.socket.fd,
            &packet,
            packet.len,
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

const Http3Setup = extern struct {
    user: *Conn,
    output: *?*c.nghttp3_conn,
    callbacks: *const c.nghttp3_callbacks,
    settings: *c.nghttp3_settings,
    callbacks_version: c_int,
    settings_version: c_int,
};

extern fn fotone_http3_create(*Http3Setup) bool;
extern fn fotone_h3_callback_header(?*c.nghttp3_conn, i64, i32, ?*c.nghttp3_rcbuf, ?*c.nghttp3_rcbuf, u8, ?*anyopaque, ?*anyopaque) c_int;
extern fn fotone_h3_callback_data(?*c.nghttp3_conn, i64, [*c]const u8, usize, ?*anyopaque, ?*anyopaque) c_int;
extern fn fotone_h3_callback_deferred(?*c.nghttp3_conn, i64, usize, ?*anyopaque, ?*anyopaque) c_int;
extern fn fotone_h3_callback_end(?*c.nghttp3_conn, i64, ?*anyopaque, ?*anyopaque) c_int;
extern fn fotone_h3_callback_close(?*c.nghttp3_conn, i64, u64, ?*anyopaque, ?*anyopaque) c_int;
extern fn fotone_h3_callback_acked(?*c.nghttp3_conn, i64, u64, ?*anyopaque, ?*anyopaque) c_int;

extern fn fotone_foundation_stream_finish(usize, usize, bool) void;
extern fn fotone_foundation_stream_submit(usize, usize) void;
extern fn fotone_foundation_stream_cancel(usize, usize) void;
extern fn fotone_foundation_stream_fail_waiting(usize) void;

comptime {
    @export(&quicTransport, .{ .name = "fotone_stream_quic_transport", .visibility = .hidden });
    @export(&http3Transport, .{ .name = "fotone_stream_http3_transport", .visibility = .hidden });
    @export(&streamRequest, .{ .name = "fotone_stream_request", .visibility = .hidden });
    @export(&requestState, .{ .name = "fotone_stream_request_state", .visibility = .hidden });
    @export(&connectionStreams, .{ .name = "fotone_stream_state", .visibility = .hidden });
    @export(&remapWaiting, .{ .name = "fotone_stream_remap_waiting", .visibility = .hidden });
    @export(&allocateWaiting, .{ .name = "fotone_stream_allocate_waiting", .visibility = .hidden });
    @export(&freeWaiting, .{ .name = "fotone_stream_free_waiting", .visibility = .hidden });
    @export(&sendRequest, .{ .name = "fotone_stream_send", .visibility = .hidden });
    @export(&requestHeaderSpans, .{ .name = "fotone_stream_request_header_spans", .visibility = .hidden });
    @export(&headerVector, .{ .name = "fotone_h3_header_vector", .visibility = .hidden });
    @export(&sinkHeader, .{ .name = "fotone_h3_sink_header", .visibility = .hidden });
    @export(&sinkData, .{ .name = "fotone_h3_sink_data", .visibility = .hidden });
    @export(&sinkFinish, .{ .name = "fotone_h3_sink_finish", .visibility = .hidden });
    @export(&consumeCredit, .{ .name = "fotone_h3_consume_credit", .visibility = .hidden });
    @export(&notifyDone, .{ .name = "fotone_stream_notify_done", .visibility = .hidden });
}

fn connection(handle: usize) *Conn {
    return @ptrFromInt(handle);
}

fn requestFrom(handle: usize) *Request {
    return @ptrFromInt(handle);
}

fn quicTransport(handle: usize) callconv(.c) ?*c.ngtcp2_conn {
    return connection(handle).conn;
}

fn http3Transport(handle: usize) callconv(.c) ?*c.nghttp3_conn {
    return connection(handle).h3;
}

fn streamRequest(handle: usize) callconv(.c) *Request {
    return requestFrom(handle);
}

comptime {
    std.debug.assert(c.NGHTTP3_H3_REQUEST_CANCELLED == 268);
    std.debug.assert(@sizeOf(c.nghttp3_vec) == 16);
    std.debug.assert(@offsetOf(c.nghttp3_vec, "len") == 8);
}

fn connectionStreams(handle: usize) callconv(.c) *StreamState {
    return &connection(handle).streams;
}

fn remapWaiting(handle: usize, items: ?[*]usize, capacity: usize, desired: usize) callconv(.c) ?[*]usize {
    const previous: []usize = if (items) |ptr| ptr[0..capacity] else &.{};
    const resized = connection(handle).gpa.remap(previous, desired) orelse return null;
    return resized.ptr;
}

fn allocateWaiting(handle: usize, capacity: usize) callconv(.c) ?[*]usize {
    const items = connection(handle).gpa.alloc(usize, capacity) catch return null;
    return items.ptr;
}

fn freeWaiting(handle: usize, items: [*]usize, capacity: usize) callconv(.c) void {
    connection(handle).gpa.free(items[0..capacity]);
}

fn requestState(handle: usize) callconv(.c) *RequestState {
    return &requestFrom(handle).state;
}

const Submission = extern struct {
    http3: *c.nghttp3_conn,
    request: *Request,
    id: i64,
    method: [*]const u8,
    method_len: usize,
    authority: [*]const u8,
    authority_len: usize,
    path: [*]const u8,
    path_len: usize,
    headers: [*]const u8,
};

comptime {
    std.debug.assert(@offsetOf(c.nghttp3_nv, "name") == 0);
    std.debug.assert(@offsetOf(c.nghttp3_nv, "value") == 8);
    std.debug.assert(@offsetOf(c.nghttp3_nv, "namelen") == 16);
    std.debug.assert(@offsetOf(c.nghttp3_nv, "valuelen") == 24);
    std.debug.assert(@offsetOf(c.nghttp3_nv, "flags") == 32);
    std.debug.assert(@sizeOf(c.nghttp3_nv) == 40);
    std.debug.assert(c.NGHTTP3_NV_FLAG_NONE == 0);
}

extern fn fotone_stream_submit_headers(*const Submission, [*]c.nghttp3_nv, [*]routes.HeaderSpan) bool;

fn sendRequest(handle: usize, request: usize, id: i64) callconv(.c) bool {
    const conn = connection(handle);
    const r = requestFrom(request);
    const input = Submission{
        .http3 = conn.h3.?,
        .request = r,
        .id = id,
        .method = r.method.ptr,
        .method_len = r.method.len,
        .authority = conn.host_z.ptr,
        .authority_len = conn.host_z.len,
        .path = r.path.ptr,
        .path_len = r.path.len,
        .headers = r.headers.ptr,
    };
    var fields: [48]c.nghttp3_nv = undefined;
    var spans: [44]routes.HeaderSpan = undefined;
    return fotone_stream_submit_headers(&input, &fields, &spans);
}

fn requestHeaderSpans(request: *Request, spans: [*]routes.HeaderSpan, count: u64) callconv(.c) u64 {
    return routes.headerSpans(request.headers, spans[0..@intCast(count)]).len;
}

fn headerVector(buffer: *const c.nghttp3_rcbuf, out: *c.nghttp3_vec) callconv(.c) void {
    out.* = c.nghttp3_rcbuf_get_buf(buffer);
}

fn sinkHeader(request: *Request, name: [*c]const u8, name_len: usize, value: [*c]const u8, value_len: usize) callconv(.c) void {
    request.sink.header(request.sink.ctx, name[0..name_len], value[0..value_len]);
}

fn sinkData(request: *Request, data: [*c]const u8, len: usize) callconv(.c) void {
    request.sink.data(request.sink.ctx, data[0..len]);
}

fn sinkFinish(conn: *Conn, request: *Request, ok: bool) callconv(.c) void {
    fotone_foundation_stream_finish(@intFromPtr(conn), @intFromPtr(request), ok);
}

fn consumeCredit(conn: *Conn, stream: i64, len: usize) callconv(.c) void {
    fotone_stream_grow_credit(@intFromPtr(conn), stream, len);
}

fn notifyDone(request: usize, ok: bool) callconv(.c) void {
    const r = requestFrom(request);
    r.sink.done(r.sink.ctx, ok);
}

const PacketWriter = extern struct {
    quic: ?*c.ngtcp2_conn,
    http3: ?*c.nghttp3_conn,
    path: *c.ngtcp2_path,
    info: *c.ngtcp2_pkt_info,
    version: c_int,
    data: [*]u8,
    capacity: usize,
    vectors: [*]c.nghttp3_vec,
    vector_capacity: usize,
    timestamp: u64,
    more_flag: u32,
    fin_flag: u32,
    stream: i64 = -1,
    fin: c_int = 0,
    count: usize = 0,
    written: isize = -1,
};

const PacketReader = extern struct {
    quic: ?*c.ngtcp2_conn,
    path: *const c.ngtcp2_path,
    info: *const c.ngtcp2_pkt_info,
    version: c_int,
};

comptime {
    std.debug.assert(@sizeOf(c.ngtcp2_vec) == @sizeOf(c.nghttp3_vec));
    std.debug.assert(@alignOf(c.ngtcp2_vec) == @alignOf(c.nghttp3_vec));
    std.debug.assert(@offsetOf(c.ngtcp2_vec, "base") == @offsetOf(c.nghttp3_vec, "base"));
    std.debug.assert(@offsetOf(c.ngtcp2_vec, "len") == @offsetOf(c.nghttp3_vec, "len"));
}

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

extern fn fotone_foundation_flush_packets(*PacketWriter, c_int, i64, i64, i64) ConnectionResult;
extern fn fotone_foundation_receive_packets(*PacketReader, c_int, [*]u8, usize, i32, i32) ConnectionResult;
extern fn fotone_foundation_tick_packets(usize, bool) ConnectionResult;

comptime {
    @export(&flushConnection, .{ .name = "fotone_packet_flush_connection", .visibility = .hidden });
    @export(&receiveConnection, .{ .name = "fotone_packet_receive_connection", .visibility = .hidden });
}

fn flushConnection(handle: usize) callconv(.c) ConnectionResult {
    connection(handle).flush() catch |err| return .from(err);
    return .success;
}

fn receiveConnection(handle: usize) callconv(.c) ConnectionResult {
    connection(handle).receive() catch |err| return .from(err);
    return .success;
}

extern fn fotone_foundation_conn_open(*const std.mem.Allocator, [*]const u8, usize, u16, *usize) ConnectionResult;
extern fn fotone_foundation_conn_close(usize) void;

comptime {
    @export(&connectionSocket, .{ .name = "fotone_conn_socket", .visibility = .hidden });
    @export(&tlsState, .{ .name = "fotone_conn_tls_state", .visibility = .hidden });
    @export(&tlsReference, .{ .name = "fotone_conn_tls_reference", .visibility = .hidden });
    @export(&createQuic, .{ .name = "fotone_conn_create_quic", .visibility = .hidden });
    @export(&allocateConnection, .{ .name = "fotone_conn_allocate_connection", .visibility = .hidden });
    @export(&allocateHost, .{ .name = "fotone_conn_allocate_host", .visibility = .hidden });
    @export(&prepareConnection, .{ .name = "fotone_conn_prepare_connection", .visibility = .hidden });
    @export(&releaseHost, .{ .name = "fotone_conn_release_host", .visibility = .hidden });
    @export(&releaseConnection, .{ .name = "fotone_conn_release_connection", .visibility = .hidden });
}

fn connectionSocket(handle: usize) callconv(.c) *SocketState {
    return &connection(handle).socket;
}

fn tlsState(handle: usize) callconv(.c) *TlsState {
    return &connection(handle).tls;
}

fn tlsReference(handle: usize) callconv(.c) *c.ngtcp2_crypto_conn_ref {
    const conn = connection(handle);
    conn.ref = .{ .get_conn = fotone_quic_crypto_connection, .user_data = conn };
    return &conn.ref;
}

fn createQuic(handle: usize) callconv(.c) bool {
    connection(handle).setupQuic() catch return false;
    return true;
}

fn allocateConnection(gpa: *const std.mem.Allocator) callconv(.c) usize {
    const conn = gpa.create(Conn) catch return 0;
    conn.gpa = gpa.*;
    return @intFromPtr(conn);
}

fn allocateHost(handle: usize, length: usize) callconv(.c) ?[*]u8 {
    const name = connection(handle).gpa.alloc(u8, length) catch return null;
    return name.ptr;
}

fn prepareConnection(handle: usize, ptr: [*:0]u8, length: usize, port: u16, start: u64) callconv(.c) void {
    const conn = connection(handle);
    conn.* = .{
        .gpa = conn.gpa, .host_z = ptr[0..length :0],
        .socket = .{ .local = &conn.local, .remote = &conn.remote, .port = port },
        .tls = .{ .name = ptr, .length = length }, .start = start,
    };
}

fn releaseHost(handle: usize) callconv(.c) void {
    const conn = connection(handle);
    conn.gpa.free(conn.host_z);
}

fn releaseConnection(handle: usize) callconv(.c) void {
    const conn = connection(handle);
    conn.gpa.destroy(conn);
}

const QuicSetup = extern struct {
    conn: usize,
    user: *Conn,
    output: *?*c.ngtcp2_conn,
    dcid: *c.ngtcp2_cid,
    scid: *c.ngtcp2_cid,
    path: *c.ngtcp2_path,
    callbacks: *const c.ngtcp2_callbacks,
    settings: *c.ngtcp2_settings,
    params: *c.ngtcp2_transport_params,
    protocol_version: u32,
    callbacks_version: c_int,
    settings_version: c_int,
    params_version: c_int,
};

const TransportPolicy = extern struct {
    unidirectional_streams: u64,
    bidirectional_data: u64,
    unidirectional_data: u64,
    connection_data: u64,
    idle_timeout: u64,
};

fn applyQuicPolicy(settings: *c.ngtcp2_settings, params: *c.ngtcp2_transport_params, timestamp: u64, policy: *const TransportPolicy) callconv(.c) void {
    settings.initial_ts = timestamp;
    params.initial_max_streams_uni = policy.unidirectional_streams;
    params.initial_max_stream_data_bidi_local = policy.bidirectional_data;
    params.initial_max_stream_data_uni = policy.unidirectional_data;
    params.initial_max_data = policy.connection_data;
    params.max_idle_timeout = policy.idle_timeout;
}

fn quicUserHandle(user: *Conn) callconv(.c) usize {
    return @intFromPtr(user);
}

extern fn fotone_quic_crypto_connection([*c]c.ngtcp2_crypto_conn_ref) ?*c.ngtcp2_conn;
extern fn fotone_quic_handshake(?*c.ngtcp2_conn, ?*anyopaque) c_int;
extern fn fotone_quic_more_streams(?*c.ngtcp2_conn, u64, ?*anyopaque) c_int;
extern fn fotone_quic_stream_data(?*c.ngtcp2_conn, u32, i64, u64, [*c]const u8, usize, ?*anyopaque, ?*anyopaque) c_int;
extern fn fotone_quic_acked(?*c.ngtcp2_conn, i64, u64, u64, ?*anyopaque, ?*anyopaque) c_int;
extern fn fotone_quic_stream_close(?*c.ngtcp2_conn, u32, i64, u64, ?*anyopaque, ?*anyopaque) c_int;
extern fn fotone_quic_stream_reset(?*c.ngtcp2_conn, i64, u64, u64, ?*anyopaque, ?*anyopaque) c_int;
extern fn fotone_quic_stop_sending(?*c.ngtcp2_conn, i64, u64, ?*anyopaque, ?*anyopaque) c_int;
extern fn fotone_quic_credit(?*c.ngtcp2_conn, i64, u64, ?*anyopaque, ?*anyopaque) c_int;

extern fn fotone_quic_create(*QuicSetup) bool;
extern fn fotone_quic_random([*c]u8, usize, [*c]const c.ngtcp2_rand_ctx) void;
extern fn fotone_quic_new_cid(?*c.ngtcp2_conn, [*c]c.ngtcp2_cid, [*c]u8, usize, ?*anyopaque) c_int;

comptime {
    std.debug.assert(c.GNUTLS_RND_RANDOM == 1);
    std.debug.assert(c.NGTCP2_MAX_CIDLEN == 20);
    std.debug.assert(c.NGTCP2_STATELESS_RESET_TOKENLEN == 16);
    std.debug.assert(c.NGTCP2_ERR_CALLBACK_FAILURE == -502);
    std.debug.assert(@sizeOf(c.ngtcp2_addr) == 16);
    std.debug.assert(@offsetOf(c.ngtcp2_addr, "addrlen") == 8);
    std.debug.assert(@sizeOf(c.ngtcp2_path) == 40);
    std.debug.assert(@offsetOf(c.ngtcp2_path, "remote") == 16);
    std.debug.assert(@offsetOf(c.ngtcp2_path, "user_data") == 32);
    std.debug.assert(c.NGTCP2_STREAM_DATA_FLAG_FIN == 1);
    std.debug.assert(c.NGTCP2_STREAM_CLOSE_FLAG_APP_ERROR_CODE_SET == 1);
    std.debug.assert(c.NGHTTP3_H3_NO_ERROR == 256);
    std.debug.assert(c.NGHTTP3_ERR_STREAM_NOT_FOUND == -110);
    std.debug.assert(@sizeOf(c.ngtcp2_crypto_conn_ref) == 16);
    std.debug.assert(@offsetOf(c.ngtcp2_crypto_conn_ref, "user_data") == 8);
    @export(&quicUserHandle, .{ .name = "fotone_quic_user_handle", .visibility = .hidden });
    @export(&applyQuicPolicy, .{ .name = "fotone_quic_apply_policy", .visibility = .hidden });
}

extern fn fotone_stream_grow_credit(usize, i64, u64) void;

comptime {
    @export(&handshakeStart, .{ .name = "fotone_h3_handshake_start", .visibility = .hidden });
    @export(&setHandshakeTime, .{ .name = "fotone_h3_set_handshake_time", .visibility = .hidden });
    @export(&createHttp3, .{ .name = "fotone_stream_create_http3", .visibility = .hidden });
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

const ResponseState = extern struct {
    bytes: usize = 0,
    status: u16 = 0,
    ok: bool = false,
};

extern fn fotone_h3_response_header(*ResponseState, *const routes.String, *const routes.String) void;
extern fn fotone_h3_response_body(*ResponseState, *Response, [*]const u8, usize) void;
extern fn fotone_h3_response_done(*ResponseState, bool) void;

pub const Response = struct {
    state: ResponseState = .{},
    body: std.ArrayList(u8) = .empty,
    gpa: std.mem.Allocator,

    fn of(ctx: ?*anyopaque) *Response {
        return @ptrCast(@alignCast(ctx.?));
    }

    fn header(ctx: ?*anyopaque, name: []const u8, value: []const u8) void {
        fotone_h3_response_header(&of(ctx).state, &routes.String.from(name), &routes.String.from(value));
    }

    fn data(ctx: ?*anyopaque, bytes: []const u8) void {
        const self = of(ctx);
        fotone_h3_response_body(&self.state, self, bytes.ptr, bytes.len);
    }

    fn done(ctx: ?*anyopaque, ok: bool) void {
        fotone_h3_response_done(&of(ctx).state, ok);
    }

    pub fn sink(self: *Response) Sink {
        return .{ .ctx = self, .header = header, .data = data, .done = done };
    }
};

fn appendResponse(response: *Response, data: [*]const u8, size: usize) callconv(.c) bool {
    response.body.appendSlice(response.gpa, data[0..size]) catch return false;
    return true;
}

const String = routes.String;

const BatchState = extern struct {
    conn: usize = 0,
    count: usize = 0,
};

const Batch = struct {
    arena: std.heap.ArenaAllocator,
    state: BatchState = .{},
    requests: []Request = &.{},
    responses: []Response = &.{},

    fn from(handle: usize) *Batch {
        return @ptrFromInt(handle);
    }
};

fn createBatch() callconv(.c) usize {
    const allocator = std.heap.c_allocator;
    const batch = allocator.create(Batch) catch return 0;
    batch.* = .{ .arena = std.heap.ArenaAllocator.init(allocator) };
    return @intFromPtr(batch);
}

fn connectBatch(handle: usize, raw: *const String, start: u64, end: u64, port: u16) callconv(.c) u32 {
    const batch = Batch.from(handle);
    const conn = Conn.open(batch.arena.allocator(), raw.data[@intCast(start)..@intCast(end)], port) catch |err|
        return @intFromEnum(ConnectionResult.from(err));
    batch.state.conn = @intFromPtr(conn);
    return 0;
}

fn allocateResponses(handle: usize, count: usize) callconv(.c) bool {
    const batch = Batch.from(handle);
    batch.responses = batch.arena.allocator().alloc(Response, count) catch return false;
    return true;
}

fn allocateRequests(handle: usize, count: usize) callconv(.c) bool {
    const batch = Batch.from(handle);
    batch.requests = batch.arena.allocator().alloc(Request, count) catch return false;
    return true;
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

fn batchState(handle: usize) callconv(.c) *BatchState {
    return &Batch.from(handle).state;
}

fn batchRequest(handle: usize, index: usize) callconv(.c) usize {
    return @intFromPtr(&Batch.from(handle).requests[index]);
}

fn batchResponse(handle: usize, index: usize) callconv(.c) *const ResponseState {
    return &Batch.from(handle).responses[index].state;
}

fn handshakeDuration(handle: usize) callconv(.c) u64 {
    return connection(handle).handshake_ns;
}

fn releaseBatch(handle: usize) callconv(.c) void {
    const batch = Batch.from(handle);
    batch.arena.deinit();
    std.heap.c_allocator.destroy(batch);
}

comptime {
    @export(&appendResponse, .{ .name = "fotone_h3_response_append", .visibility = .hidden });
    @export(&createBatch, .{ .name = "fotone_h3_batch_create", .visibility = .hidden });
    @export(&connectBatch, .{ .name = "fotone_h3_batch_connect", .visibility = .hidden });
    @export(&allocateResponses, .{ .name = "fotone_h3_batch_responses", .visibility = .hidden });
    @export(&allocateRequests, .{ .name = "fotone_h3_batch_requests", .visibility = .hidden });
    @export(&bindBatchRequest, .{ .name = "fotone_h3_batch_bind", .visibility = .hidden });
    @export(&batchState, .{ .name = "fotone_h3_batch_state", .visibility = .hidden });
    @export(&batchRequest, .{ .name = "fotone_h3_batch_request", .visibility = .hidden });
    @export(&batchResponse, .{ .name = "fotone_h3_batch_response", .visibility = .hidden });
    @export(&handshakeDuration, .{ .name = "fotone_h3_handshake_duration", .visibility = .hidden });
    @export(&releaseBatch, .{ .name = "fotone_h3_batch_release", .visibility = .hidden });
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
