pub const String = extern struct {
    data: [*]const u8,
    length: usize,
    owned: u8 = 0,

    fn from(value: []const u8) String {
        return .{ .data = value.ptr, .length = value.len };
    }
};

pub const Alternative = extern struct { port: u16, max_age: u32 };
pub const Route = extern struct { port: u16 = 0, expires: u64 = 0, broken_until: u64 = 0 };

extern fn fotone_net_parse_alternative(*const String, *Alternative) bool;
extern fn fotone_net_clear_route(*const String) bool;
extern fn fotone_net_route_enabled(*const String) bool;
extern fn fotone_net_remember_route(*Route, *const Alternative, u64) void;
extern fn fotone_net_route_available(*const Route, u64) bool;
extern fn fotone_net_defer_route(*Route, u64) void;

pub fn parse(value: []const u8) ?Alternative {
    var alt: Alternative = undefined;
    if (!fotone_net_parse_alternative(&String.from(value), &alt)) return null;
    return alt;
}

pub fn clears(value: []const u8) bool {
    return fotone_net_clear_route(&String.from(value));
}

pub fn enabled(value: []const u8) bool {
    return fotone_net_route_enabled(&String.from(value));
}

pub fn remember(route: *Route, alt: *const Alternative, now: u64) void {
    fotone_net_remember_route(route, alt, now);
}

pub fn available(route: *const Route, now: u64) bool {
    return fotone_net_route_available(route, now);
}

pub fn deferRetry(route: *Route, now: u64) void {
    fotone_net_defer_route(route, now);
}

pub const Url = struct { host: []const u8, port: u16, path: []const u8 };

const UrlParts = extern struct {
    host_start: u64,
    host_end: u64,
    path_start: u64,
    port: u16,
};

pub const HeaderSpan = [4]u64;

extern fn fotone_net_parse_url(*const String, *UrlParts) bool;
extern fn fotone_net_header_spans(*const String, [*]HeaderSpan, u64) u64;
extern fn fotone_net_poll_timeout(u64, u64, u64) u64;
extern fn fotone_net_deadline_reached(u64, u64) bool;
extern fn fotone_net_wait_exceeded(u64, u64, u64) bool;

pub fn parseUrl(value: []const u8) ?Url {
    var parts: UrlParts = undefined;
    if (!fotone_net_parse_url(&String.from(value), &parts)) return null;
    const path = if (parts.path_start == value.len) "/" else value[@intCast(parts.path_start)..];
    return .{ .host = value[@intCast(parts.host_start)..@intCast(parts.host_end)], .port = parts.port, .path = path };
}

pub fn headerSpans(value: []const u8, spans: []HeaderSpan) []HeaderSpan {
    const count = fotone_net_header_spans(&String.from(value), spans.ptr, spans.len);
    return spans[0..@intCast(count)];
}

pub fn pollTimeout(expiry: u64, now: u64, cap: u64) c_int {
    return @intCast(fotone_net_poll_timeout(expiry, now, cap));
}

pub const deadlineReached = fotone_net_deadline_reached;
pub const waitExceeded = fotone_net_wait_exceeded;

extern fn fotone_net_response_status(*const String, *const String, u16) u16;
extern fn fotone_net_response_success(bool, u16) bool;

pub fn responseStatus(name: []const u8, value: []const u8, status: u16) u16 {
    return fotone_net_response_status(&String.from(name), &String.from(value), status);
}

pub const responseSuccess = fotone_net_response_success;
