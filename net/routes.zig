const String = extern struct {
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
