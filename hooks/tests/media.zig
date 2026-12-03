const std = @import("std");

pub const Need = extern struct { offset: u64, length: u32, pad: u32 = 0 };
pub const LIMIT = 32 << 20;
pub const BACK = 1 << 20;
pub const AHEAD = 1 << 20;

const MediaTake = extern struct {
    data: ?[*]const u8,
    length: usize,
    kind: u32,
};

extern fn fotone_media_stream_feed(*Stream, u64, [*]const u8, usize) u32;
extern fn fotone_media_stream_take(*Stream, u64, u32, *MediaTake) void;
extern fn fotone_media_stream_consume(*Stream, u64) void;
extern fn fotone_media_stream_reset(*Stream, u64) void;
extern fn fotone_media_stream_dispose(*Stream) void;
extern fn fotone_media_caps_field([*]const u8, usize, [*]const u8, usize, *u32) bool;

pub const Stream = extern struct {
    start: u64 = 0,
    data: ?[*]u8 = null,
    length: usize = 0,
    capacity: usize = 0,
    end: u64 = 0,
    end_known: bool = false,
    stopped: bool = false,

    pub const Fed = enum(u32) { ok, stale, full };
    pub const Take = union(enum) { bytes: []const u8, wait, eof, miss };

    pub fn feed(self: *Stream, offset: u64, data: []const u8) Fed {
        return @enumFromInt(fotone_media_stream_feed(self, offset, data.ptr, data.len));
    }

    pub fn take(self: *Stream, want: Need) Take {
        var out: MediaTake = undefined;
        fotone_media_stream_take(self, want.offset, want.length, &out);
        return switch (out.kind) {
            0 => .{ .bytes = out.data.?[0..out.length] },
            1 => .wait,
            2 => .eof,
            3 => .miss,
            else => unreachable,
        };
    }

    pub fn consume(self: *Stream, upto: u64) void {
        fotone_media_stream_consume(self, upto);
    }

    pub fn reset(self: *Stream, offset: u64) void {
        fotone_media_stream_reset(self, offset);
    }

    pub fn finish(self: *Stream, offset: u64) void {
        self.end = offset;
        self.end_known = true;
    }

    pub fn deinit(self: *Stream) void {
        fotone_media_stream_dispose(self);
    }
};

comptime {
    std.debug.assert(@sizeOf(Stream) == 48);
    std.debug.assert(@offsetOf(Stream, "end_known") == 40);
    std.debug.assert(@sizeOf(MediaTake) == 24);
}

pub fn field(caps: []const u8, name: []const u8) ?u32 {
    var out: u32 = undefined;
    if (!fotone_media_caps_field(caps.ptr, caps.len, name.ptr, name.len, &out)) return null;
    return out;
}

test "the stream hands out bytes in order and drops what was sent" {
    var s: Stream = .{};
    defer s.deinit();
    try std.testing.expectEqual(Stream.Fed.ok, s.feed(0, "abcdef"));
    try std.testing.expectEqual(Stream.Fed.stale, s.feed(2, "xx"));
    const t = s.take(.{ .offset = 0, .length = 4 });
    try std.testing.expectEqualStrings("abcd", t.bytes);
    s.consume(4);
    try std.testing.expectEqualStrings("cdef", s.take(.{ .offset = 2, .length = 100 }).bytes);
    try std.testing.expectEqualStrings("ef", s.take(.{ .offset = 4, .length = 100 }).bytes);
    s.consume(6);
    try std.testing.expect(s.take(.{ .offset = 6, .length = 1 }) == .wait);
    try std.testing.expect(s.take(.{ .offset = 6 + AHEAD, .length = 1 }) == .wait);
    try std.testing.expect(s.take(.{ .offset = 7 + AHEAD, .length = 1 }) == .miss);
    s.finish(6);
    try std.testing.expect(s.take(.{ .offset = 6, .length = 1 }) == .eof);
    s.reset(BACK * 4);
    try std.testing.expect(s.take(.{ .offset = 1, .length = 1 }) == .miss);
}

test "a full buffer asks for a fresh download once drained" {
    var s: Stream = .{};
    defer s.deinit();
    const big = try std.testing.allocator.alloc(u8, LIMIT);
    defer std.testing.allocator.free(big);
    try std.testing.expectEqual(Stream.Fed.ok, s.feed(0, big));
    try std.testing.expectEqual(Stream.Fed.full, s.feed(LIMIT, "z"));
    s.consume(LIMIT);
    try std.testing.expectEqual(@as(u64, LIMIT - BACK), s.start);
    try std.testing.expect(s.take(.{ .offset = LIMIT, .length = 1 }) == .miss);
    s.reset(LIMIT);
    try std.testing.expectEqual(Stream.Fed.ok, s.feed(LIMIT, "z"));
}

test "caps fields parse" {
    const caps = "video/x-raw, width=(int)320, height=(int)240, format=(string)BGRA";
    try std.testing.expectEqual(@as(?u32, 320), field(caps, "width"));
    try std.testing.expectEqual(@as(?u32, 240), field(caps, "height"));
    try std.testing.expectEqual(@as(?u32, null), field(caps, "depth"));
}
