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

const RequestState = extern struct {
    id: i64 = -1,
    finished: bool = false,
};

const Request = extern struct {
    bytes: RequestBytes,
    context: usize,
    sink: TransportSink,
    state: RequestState = .{},
};

comptime {
    std.debug.assert(@sizeOf(Request) == 96);
    std.debug.assert(@offsetOf(Request, "state") == 80);
    std.debug.assert(@sizeOf(c.GMutex) == @sizeOf(usize));
    std.debug.assert(@alignOf(c.GMutex) == @alignOf(usize));
    std.debug.assert(c.EFD_CLOEXEC == 524288 and c.EFD_NONBLOCK == 2048);
}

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

comptime {
    std.debug.assert(c.SOCK_DGRAM == 2);
    std.debug.assert(c.SOCK_NONBLOCK == 2048 and c.SOCK_CLOEXEC == 524288);
    std.debug.assert(@sizeOf(c.socklen_t) == 4);
    std.debug.assert(@sizeOf(c.struct_sockaddr_storage) == 128);
    std.debug.assert(@alignOf(c.struct_sockaddr_storage) == 8);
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

comptime {
    std.debug.assert(c.NGHTTP3_H3_REQUEST_CANCELLED == 268);
    std.debug.assert(@sizeOf(c.nghttp3_vec) == 16);
    std.debug.assert(@offsetOf(c.nghttp3_vec, "len") == 8);
}

comptime {
    std.debug.assert(@offsetOf(c.nghttp3_nv, "name") == 0);
    std.debug.assert(@offsetOf(c.nghttp3_nv, "value") == 8);
    std.debug.assert(@offsetOf(c.nghttp3_nv, "namelen") == 16);
    std.debug.assert(@offsetOf(c.nghttp3_nv, "valuelen") == 24);
    std.debug.assert(@offsetOf(c.nghttp3_nv, "flags") == 32);
    std.debug.assert(@sizeOf(c.nghttp3_nv) == 40);
    std.debug.assert(c.NGHTTP3_NV_FLAG_NONE == 0);
}

comptime {
    std.debug.assert(@sizeOf(c.ngtcp2_path_storage) == 96);
    std.debug.assert(@alignOf(c.ngtcp2_path_storage) == 8);
    std.debug.assert(@offsetOf(c.ngtcp2_path_storage, "path") == 0);
    std.debug.assert(@sizeOf(c.ngtcp2_pkt_info) == 8);
    std.debug.assert(@alignOf(c.ngtcp2_pkt_info) == 8);
    std.debug.assert(@offsetOf(c.ngtcp2_pkt_info, "ecn") == 0);
    std.debug.assert(c.NGTCP2_PKT_INFO_VERSION == 1);
    std.debug.assert(c.NGTCP2_WRITE_STREAM_FLAG_MORE == 1);
    std.debug.assert(c.NGTCP2_WRITE_STREAM_FLAG_FIN == 2);
    std.debug.assert(c.NGTCP2_ERR_STREAM_DATA_BLOCKED == -208);
    std.debug.assert(c.NGTCP2_ERR_STREAM_SHUT_WR == -219);
    std.debug.assert(c.NGTCP2_ERR_WRITE_MORE == -230);
    std.debug.assert(c.NGTCP2_ERR_DRAINING == -224);
    std.debug.assert(c.NGTCP2_ERR_CLOSING == -223);
    std.debug.assert(@sizeOf(c.ngtcp2_vec) == @sizeOf(c.nghttp3_vec));
    std.debug.assert(@alignOf(c.ngtcp2_vec) == @alignOf(c.nghttp3_vec));
    std.debug.assert(@offsetOf(c.ngtcp2_vec, "base") == @offsetOf(c.nghttp3_vec, "base"));
    std.debug.assert(@offsetOf(c.ngtcp2_vec, "len") == @offsetOf(c.nghttp3_vec, "len"));
}

comptime {
    std.debug.assert(@sizeOf(c.nghttp3_callbacks) == 144);
    std.debug.assert(@alignOf(c.nghttp3_callbacks) == 8);
    std.debug.assert(@sizeOf(c.nghttp3_settings) == 64);
    std.debug.assert(@alignOf(c.nghttp3_settings) == 8);
    std.debug.assert(@offsetOf(c.nghttp3_callbacks, "acked_stream_data") == 0);
    std.debug.assert(@offsetOf(c.nghttp3_callbacks, "stream_close") == 8);
    std.debug.assert(@offsetOf(c.nghttp3_callbacks, "recv_data") == 16);
    std.debug.assert(@offsetOf(c.nghttp3_callbacks, "deferred_consume") == 24);
    std.debug.assert(@offsetOf(c.nghttp3_callbacks, "recv_header") == 40);
    std.debug.assert(@offsetOf(c.nghttp3_callbacks, "end_stream") == 88);
    std.debug.assert(c.NGHTTP3_CALLBACKS_VERSION == 2);
    std.debug.assert(c.NGHTTP3_SETTINGS_VERSION == 3);
}

comptime {
    std.debug.assert(c.NGTCP2_PROTO_VER_V1 == 1);
    std.debug.assert(c.NGTCP2_CALLBACKS_VERSION == 2);
    std.debug.assert(c.NGTCP2_SETTINGS_VERSION == 3);
    std.debug.assert(c.NGTCP2_TRANSPORT_PARAMS_VERSION == 1);
    std.debug.assert(@sizeOf(c.ngtcp2_callbacks) == 328);
    std.debug.assert(@alignOf(c.ngtcp2_callbacks) == 8);
    std.debug.assert(@sizeOf(c.ngtcp2_settings) == 200);
    std.debug.assert(@alignOf(c.ngtcp2_settings) == 8);
    std.debug.assert(@sizeOf(c.ngtcp2_transport_params) == 344);
    std.debug.assert(@alignOf(c.ngtcp2_transport_params) == 8);
    std.debug.assert(@sizeOf(c.ngtcp2_cid) == 32);
    std.debug.assert(@alignOf(c.ngtcp2_cid) == 8);
    std.debug.assert(@offsetOf(c.ngtcp2_callbacks, "client_initial") == 0);
    std.debug.assert(@offsetOf(c.ngtcp2_callbacks, "recv_crypto_data") == 16);
    std.debug.assert(@offsetOf(c.ngtcp2_callbacks, "handshake_completed") == 24);
    std.debug.assert(@offsetOf(c.ngtcp2_callbacks, "encrypt") == 40);
    std.debug.assert(@offsetOf(c.ngtcp2_callbacks, "decrypt") == 48);
    std.debug.assert(@offsetOf(c.ngtcp2_callbacks, "hp_mask") == 56);
    std.debug.assert(@offsetOf(c.ngtcp2_callbacks, "recv_stream_data") == 64);
    std.debug.assert(@offsetOf(c.ngtcp2_callbacks, "acked_stream_data_offset") == 72);
    std.debug.assert(@offsetOf(c.ngtcp2_callbacks, "stream_close") == 88);
    std.debug.assert(@offsetOf(c.ngtcp2_callbacks, "recv_retry") == 104);
    std.debug.assert(@offsetOf(c.ngtcp2_callbacks, "extend_max_local_streams_bidi") == 112);
    std.debug.assert(@offsetOf(c.ngtcp2_callbacks, "rand") == 128);
    std.debug.assert(@offsetOf(c.ngtcp2_callbacks, "get_new_connection_id") == 136);
    std.debug.assert(@offsetOf(c.ngtcp2_callbacks, "update_key") == 152);
    std.debug.assert(@offsetOf(c.ngtcp2_callbacks, "stream_reset") == 176);
    std.debug.assert(@offsetOf(c.ngtcp2_callbacks, "extend_max_stream_data") == 200);
    std.debug.assert(@offsetOf(c.ngtcp2_callbacks, "delete_crypto_aead_ctx") == 232);
    std.debug.assert(@offsetOf(c.ngtcp2_callbacks, "delete_crypto_cipher_ctx") == 240);
    std.debug.assert(@offsetOf(c.ngtcp2_callbacks, "get_path_challenge_data") == 272);
    std.debug.assert(@offsetOf(c.ngtcp2_callbacks, "stream_stop_sending") == 280);
    std.debug.assert(@offsetOf(c.ngtcp2_callbacks, "version_negotiation") == 288);
    std.debug.assert(@offsetOf(c.ngtcp2_transport_params, "initial_max_stream_data_bidi_local") == 192);
    std.debug.assert(@offsetOf(c.ngtcp2_transport_params, "initial_max_stream_data_uni") == 208);
    std.debug.assert(@offsetOf(c.ngtcp2_transport_params, "initial_max_data") == 216);
    std.debug.assert(@offsetOf(c.ngtcp2_transport_params, "initial_max_streams_uni") == 232);
    std.debug.assert(@offsetOf(c.ngtcp2_transport_params, "max_idle_timeout") == 240);
    std.debug.assert(@offsetOf(c.ngtcp2_settings, "initial_ts") == 16);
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
