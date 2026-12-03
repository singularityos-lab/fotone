const std = @import("std");
const builtin = @import("builtin");
const c = @import("../c.zig").c;

const ENTRY = switch (builtin.cpu.arch) {
    .x86_64 => "_platform_specific/linux_x64/libwidevinecdm.so",
    .aarch64 => "_platform_specific/linux_arm64/libwidevinecdm.so",
    else => @compileError("unsupported Widevine test target"),
};

const Offer = extern struct {
    url: [*:0]const u8,
    digest: [*:0]const u8,
    size: usize,
    version: [*:0]const u8,
};

const Source = extern struct {
    data: [*]const u8,
    length: usize,
    owned: u8 = 0,
};

extern fn fotone_widevine_offer(*const Source, *c_int) ?*Offer;
extern fn fotone_widevine_offer_free(*Offer) void;
extern fn fotone_widevine_archive_offset([*]const u8, usize, *usize) bool;
extern fn fotone_widevine_unzip([*]const u8, usize, [*:0]const u8, *c_int) ?*c.GBytes;

fn parseOffer(text: []const u8) !*Offer {
    var failure: c_int = 0;
    return fotone_widevine_offer(&.{ .data = text.ptr, .length = text.len }, &failure) orelse switch (failure) {
        2 => error.NoUpdate,
        3 => error.NoSecureUrl,
        else => error.BadResponse,
    };
}

fn bytesOf(b: *c.GBytes) []const u8 {
    var n: usize = 0;
    const p: ?[*]const u8 = @ptrCast(c.g_bytes_get_data(b, &n));
    return if (p) |x| x[0..n] else &[_]u8{};
}

test "the update answer names a secure package with its checksum" {
    const answer =
        \\)]}'
        \\{"response":{"app":[{"appid":"x","status":"ok","updatecheck":{"status":"ok","urls":{"url":[{"codebase":"http://a.example/p/"},{"codebase":"https://b.example/p/"}]},"manifest":{"version":"4.10.3112.0","packages":{"package":[{"hash_sha256":"1bf1f200dcccd461b2d029d000d0fcf800f0571c932db31467b9d5d301e0a98f","size":21970001,"name":"m_4.10.3112.0_linux64.crx3"}]}}}}]}}
    ;
    const o = try parseOffer(answer);
    defer fotone_widevine_offer_free(o);
    try std.testing.expectEqualStrings("https://b.example/p/m_4.10.3112.0_linux64.crx3", std.mem.span(o.url));
    try std.testing.expectEqual(@as(usize, 21970001), o.size);
    try std.testing.expectEqualStrings("1bf1f200dcccd461b2d029d000d0fcf800f0571c932db31467b9d5d301e0a98f", std.mem.span(o.digest));
    try std.testing.expectEqualStrings("4.10.3112.0", std.mem.span(o.version));
    try std.testing.expectError(error.NoUpdate, parseOffer("{\"response\":{\"app\":[{\"updatecheck\":{\"status\":\"noupdate\"}}]}}"));
}

fn zipOne(buf: []u8, name: []const u8, data: []const u8, method: u16, stored: []const u8) []u8 {
    var w: std.ArrayList(u8) = .initBuffer(buf);
    const crc = std.hash.Crc32.hash(data);
    const le = struct {
        fn put(l: *std.ArrayList(u8), comptime T: type, v: T) void {
            var b: [@sizeOf(T)]u8 = undefined;
            std.mem.writeInt(T, &b, v, .little);
            l.appendSliceBounded(&b) catch unreachable;
        }
    };
    le.put(&w, u32, 0x04034b50);
    le.put(&w, u16, 20);
    le.put(&w, u16, 0);
    le.put(&w, u16, method);
    le.put(&w, u32, 0);
    le.put(&w, u32, crc);
    le.put(&w, u32, @intCast(stored.len));
    le.put(&w, u32, @intCast(data.len));
    le.put(&w, u16, @intCast(name.len));
    le.put(&w, u16, 0);
    w.appendSliceBounded(name) catch unreachable;
    w.appendSliceBounded(stored) catch unreachable;
    const cd = w.items.len;
    le.put(&w, u32, 0x02014b50);
    le.put(&w, u16, 20);
    le.put(&w, u16, 20);
    le.put(&w, u16, 0);
    le.put(&w, u16, method);
    le.put(&w, u32, 0);
    le.put(&w, u32, crc);
    le.put(&w, u32, @intCast(stored.len));
    le.put(&w, u32, @intCast(data.len));
    le.put(&w, u16, @intCast(name.len));
    le.put(&w, u16, 0);
    le.put(&w, u16, 0);
    le.put(&w, u16, 0);
    le.put(&w, u16, 0);
    le.put(&w, u32, 0);
    le.put(&w, u32, 0);
    w.appendSliceBounded(name) catch unreachable;
    const cd_len = w.items.len - cd;
    le.put(&w, u32, 0x06054b50);
    le.put(&w, u16, 0);
    le.put(&w, u16, 0);
    le.put(&w, u16, 1);
    le.put(&w, u16, 1);
    le.put(&w, u32, @intCast(cd_len));
    le.put(&w, u32, @intCast(cd));
    le.put(&w, u16, 0);
    return w.items;
}

fn crxZip(crx: []const u8) ![]const u8 {
    var offset: usize = 0;
    if (!fotone_widevine_archive_offset(crx.ptr, crx.len, &offset)) return error.NotCrx;
    return crx[offset..];
}

fn unzip(zip: []const u8, name: [*:0]const u8) !*c.GBytes {
    var failure: c_int = 0;
    return fotone_widevine_unzip(zip.ptr, zip.len, name, &failure) orelse switch (failure) {
        2 => error.MissingEntry,
        3 => error.UnsupportedZip,
        4 => error.BadChecksum,
        else => error.BadZip,
    };
}

test "component packages unpack stored and deflated modules" {
    const module = "\x7fELF fake module " ** 40;
    var buf: [4096]u8 = undefined;
    var crx: [4200]u8 = undefined;
    @memcpy(crx[0..4], "Cr24");
    std.mem.writeInt(u32, crx[4..8], 3, .little);
    std.mem.writeInt(u32, crx[8..12], 4, .little);
    const stored = zipOne(&buf, ENTRY, module, 0, module);
    @memcpy(crx[16..][0..stored.len], stored);
    const got = try unzip(try crxZip(crx[0 .. 16 + stored.len]), ENTRY);
    defer c.g_bytes_unref(got);
    try std.testing.expectEqualStrings(module, bytesOf(got));

    const z = c.g_zlib_compressor_new(c.G_ZLIB_COMPRESSOR_FORMAT_RAW, -1);
    defer c.g_object_unref(z);
    var packed_buf: [1024]u8 = undefined;
    var read: usize = 0;
    var written: usize = 0;
    _ = c.g_converter_convert(@ptrCast(z), module.ptr, module.len, &packed_buf, packed_buf.len, c.G_CONVERTER_INPUT_AT_END, &read, &written, null);
    var buf2: [4096]u8 = undefined;
    const deflated = zipOne(&buf2, ENTRY, module, 8, packed_buf[0..written]);
    const got2 = try unzip(deflated, ENTRY);
    defer c.g_bytes_unref(got2);
    try std.testing.expectEqualStrings(module, bytesOf(got2));
    try std.testing.expectError(error.MissingEntry, unzip(deflated, "other"));
}
