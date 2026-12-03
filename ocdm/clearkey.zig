const std = @import("std");

pub const KEY_SYSTEM = "org.w3.clearkey";

pub const Kid = [16]u8;

pub const Key = extern struct {
    id: Kid,
    value: [16]u8,
};

extern fn fotone_ocdm_clearkey_ids([*]const u8, usize, [*]const u8, usize, [*]Kid, usize) isize;
extern fn fotone_ocdm_clearkey_request([*]const Kid, usize, bool, [*]u8, usize) isize;
extern fn fotone_ocdm_clearkey_license([*]const u8, usize, [*]Key, usize) isize;

pub fn initKids(init_type: []const u8, data: []const u8, out: []Kid) !usize {
    const n = fotone_ocdm_clearkey_ids(init_type.ptr, init_type.len, data.ptr, data.len, out.ptr, out.len);
    if (n < 0) return error.BadInitData;
    return @intCast(n);
}

pub fn request(out: []u8, kids: []const Kid, persistent: bool) ![]u8 {
    const n = fotone_ocdm_clearkey_request(kids.ptr, kids.len, persistent, out.ptr, out.len);
    if (n < 0) return error.OutOfMemory;
    return out[0..@intCast(n)];
}

pub fn license(json: []const u8, out: []Key) !usize {
    const n = fotone_ocdm_clearkey_license(json.ptr, json.len, out.ptr, out.len);
    if (n < 0) return error.NoKeys;
    return @intCast(n);
}

test "init data gives the key ids to ask for" {
    var kids: [4]Kid = undefined;
    var pssh: [52]u8 = .{0} ** 52;
    std.mem.writeInt(u32, pssh[0..4], 52, .big);
    @memcpy(pssh[4..8], "pssh");
    pssh[8] = 1;
    std.mem.writeInt(u32, pssh[28..32], 1, .big);
    @memset(pssh[32..48], 0xab);
    try std.testing.expectEqual(@as(usize, 1), try initKids("cenc", &pssh, &kids));
    try std.testing.expectEqual(@as(u8, 0xab), kids[0][15]);
    try std.testing.expectEqual(@as(usize, 1), try initKids("keyids", "{\"kids\":[\"AAECAwQFBgcICQoLDA0ODw\"]}", &kids));
    try std.testing.expectEqual(@as(u8, 15), kids[0][15]);
    var buf: [128]u8 = undefined;
    try std.testing.expectEqualStrings("{\"kids\":[\"AAECAwQFBgcICQoLDA0ODw\"],\"type\":\"temporary\"}", try request(&buf, kids[0..1], false));
}

test "licenses are JSON web key sets" {
    var keys: [2]Key = undefined;
    const n = try license("{\"keys\":[{\"kty\":\"oct\",\"kid\":\"AAECAwQFBgcICQoLDA0ODw\",\"k\":\"EBESExQVFhcYGRobHB0eHw==\"}],\"type\":\"temporary\"}", &keys);
    try std.testing.expectEqual(@as(usize, 1), n);
    try std.testing.expectEqual(@as(u8, 0x1f), keys[0].value[15]);
}
