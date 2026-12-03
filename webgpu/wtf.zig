const std = @import("std");

pub const FLAG_8BIT: u32 = 1 << 2;

pub const StringImpl = extern struct {
    refs: u32,
    len: u32,
    data: ?*const anyopaque,
    hash_flags: u32,
};

pub const String = extern struct {
    impl: ?*StringImpl = null,
};

pub fn Vector(comptime T: type) type {
    return extern struct {
        buffer: ?[*]T,
        capacity: u32,
        size: u32,

        pub fn items(v: *const @This()) []T {
            const b = v.buffer orelse return &.{};
            return b[0..v.size];
        }
    };
}

pub fn Optional(comptime T: type) type {
    return extern struct {
        value: T,
        engaged: bool,

        pub fn get(o: *const @This()) ?T {
            return if (o.engaged) o.value else null;
        }
    };
}

pub fn Span(comptime T: type) type {
    return extern struct {
        ptr: ?[*]T,
        len: usize,

        pub fn of(s: []T) @This() {
            return .{ .ptr = if (s.len == 0) null else s.ptr, .len = s.len };
        }

        pub fn slice(s: @This()) []T {
            const p = s.ptr orelse return &.{};
            return p[0..s.len];
        }
    };
}

pub fn ConstSpan(comptime T: type) type {
    return extern struct {
        ptr: ?[*]const T,
        len: usize,

        pub fn slice(s: @This()) []const T {
            const p = s.ptr orelse return &.{};
            return p[0..s.len];
        }
    };
}

extern fn fotone_webgpu_wtf_encode(?*const StringImpl, ?[*]u8) usize;
extern fn fotone_webgpu_wtf_drop(*String) void;
extern fn fotone_webgpu_wtf_from_utf8(*String, ?[*]const u8, usize) void;

pub fn utf8(gpa: std.mem.Allocator, s: String) ![:0]u8 {
    const size = fotone_webgpu_wtf_encode(s.impl, null);
    const out = try gpa.allocSentinel(u8, size, 0);
    if (size != 0) _ = fotone_webgpu_wtf_encode(s.impl, out.ptr);
    return out;
}

pub fn deref(s: *String) void {
    fotone_webgpu_wtf_drop(s);
}

pub fn fromUtf8(text: []const u8) String {
    var s: String = .{};
    fotone_webgpu_wtf_from_utf8(&s, if (text.len == 0) null else text.ptr, text.len);
    return s;
}

test "8-bit and 16-bit strings convert to utf-8" {
    const gpa = std.testing.allocator;
    const latin = "caf\xe9";
    var a = StringImpl{ .refs = 3, .len = 4, .data = latin, .hash_flags = FLAG_8BIT };
    const s8 = try utf8(gpa, .{ .impl = &a });
    defer gpa.free(s8);
    try std.testing.expectEqualStrings("café", s8);
    const wide = [_]u16{ 'f', 'n', ' ', 0x03bb };
    var b = StringImpl{ .refs = 3, .len = 4, .data = &wide, .hash_flags = 0 };
    const s16 = try utf8(gpa, .{ .impl = &b });
    defer gpa.free(s16);
    try std.testing.expectEqualStrings("fn λ", s16);
    const empty = try utf8(gpa, .{});
    defer gpa.free(empty);
    try std.testing.expectEqual(@as(usize, 0), empty.len);
}
