const std = @import("std");
const c = @import("c.zig").c;
const cenc = @import("cenc.zig");
const ocdm = @import("ocdm.zig");

pub const KEY_SYSTEM = "com.widevine.alpha";
extern fn fotone_ocdm_widevine_valid_name([*]const u8, usize) bool;
extern fn fotone_ocdm_widevine_probe() bool;
extern fn fotone_ocdm_widevine_decrypt(*const ocdm.GstDecryptInput) c.OpenCDMError;

fn decrypt(_: *ocdm.Session, mode: cenc.Mode, pattern: cenc.Pattern, kid: []const u8, iv: []const u8, data: []u8, subs: []const cenc.Subsample) c.OpenCDMError {
    const input: ocdm.GstDecryptInput = .{
        .kid = kid.ptr, .kid_size = kid.len, .iv = iv.ptr, .iv_size = iv.len,
        .data = data.ptr, .size = data.len, .subs = if (subs.len != 0) subs.ptr else null,
        .count = subs.len, .cipher = .{ .mode = @intFromEnum(mode), .crypt = pattern.crypt, .skip = pattern.skip },
    };
    return fotone_ocdm_widevine_decrypt(&input);
}

test "the widevine bridge drives a module through its vtables on one thread" {
    const fixture: [:0]const u8 = @import("ocdm_test_options").widevine_path ++ "\x00";
    try std.testing.expect(c.g_setenv("FOTONE_WIDEVINE", fixture.ptr, 1) != 0);
    defer c.g_unsetenv("FOTONE_WIDEVINE");
    try std.testing.expect(fotone_ocdm_widevine_probe());
    try std.testing.expectEqual(@as(c.OpenCDMError, c.ERROR_NONE), @import("ocdm.zig").opencdm_is_type_supported(KEY_SYSTEM, "video/mp4"));
    const sys: *ocdm.System = @ptrCast(@alignCast(@import("ocdm.zig").opencdm_create_system(KEY_SYSTEM).?));
    const Probe = struct {
        var msg: [32]u8 = undefined;
        var len: usize = 0;
        var done: usize = 0;
        fn onChallenge(_: ?*c.OpenCDMSession, _: ?*anyopaque, _: [*c]const u8, ch: [*c]const u8, n: u16) callconv(.c) void {
            len = n;
            @memcpy(msg[0..n], ch[0..n]);
        }
        fn onDone(_: ?*const c.OpenCDMSession, _: ?*anyopaque) callconv(.c) void {
            done += 1;
        }
    };
    var cbs: c.OpenCDMSessionCallbacks = .{ .process_challenge_callback = Probe.onChallenge, .keys_updated_callback = Probe.onDone };
    var raw: ?*c.OpenCDMSession = null;
    const init = [_]u8{0} ** 32;
    try std.testing.expectEqual(@as(c.OpenCDMError, c.ERROR_NONE), @import("ocdm.zig").opencdm_construct_session(@ptrCast(sys), c.Temporary, "cenc", &init, init.len, null, 0, &cbs, null, &raw));
    try std.testing.expectEqualStrings("0:Type:challenge", Probe.msg[0..Probe.len]);
    try std.testing.expectEqualStrings("abc123", std.mem.span(@import("ocdm.zig").opencdm_session_id(raw)));
    try std.testing.expectEqual(@as(c.OpenCDMError, c.ERROR_NONE), @import("ocdm.zig").opencdm_session_update(raw, "license", 7));
    try std.testing.expectEqual(@as(usize, 1), Probe.done);
    const kid = [_]u8{7} ** 16;
    try std.testing.expectEqual(@as(c.KeyStatus, c.Usable), @import("ocdm.zig").opencdm_session_status(raw, &kid, 16));
    const s: *ocdm.Session = @ptrCast(@alignCast(raw.?));
    var data = [_]u8{ 1, 2, 3 };
    try std.testing.expectEqual(@as(c.OpenCDMError, c.ERROR_NONE), decrypt(s, .ctr, .{}, &kid, &[_]u8{0} ** 8, &data, &.{}));
    try std.testing.expectEqualSlices(u8, &.{ 0xfe, 0xfd, 0xfc }, &data);
    _ = @import("ocdm.zig").opencdm_session_close(raw);
    _ = @import("ocdm.zig").opencdm_destruct_session(raw);
    _ = @import("ocdm.zig").opencdm_destruct_system(@ptrCast(sys));
}

test "storage names cannot leave the store" {
    try std.testing.expect(fotone_ocdm_widevine_valid_name("license.bin", 11));
    try std.testing.expect(!fotone_ocdm_widevine_valid_name("../x", 4));
    try std.testing.expect(!fotone_ocdm_widevine_valid_name("_hidden", 7));
    try std.testing.expect(!fotone_ocdm_widevine_valid_name("", 0));
}
