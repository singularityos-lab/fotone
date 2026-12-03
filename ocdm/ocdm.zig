const std = @import("std");
const c = @import("c.zig").c;
const cenc = @import("cenc.zig");
const clearkey = @import("clearkey.zig");
const widevine = @import("widevine.zig");

pub const System = opaque {};

pub const Session = opaque {};

pub const opencdm_is_type_supported = c.opencdm_is_type_supported;
pub const opencdm_create_system = c.opencdm_create_system;
pub const opencdm_destruct_system = c.opencdm_destruct_system;
pub const opencdm_construct_session = c.opencdm_construct_session;
pub const opencdm_get_system_session = c.opencdm_get_system_session;
pub const opencdm_destruct_session = c.opencdm_destruct_session;
pub const opencdm_session_id = c.opencdm_session_id;
pub const opencdm_session_status = c.opencdm_session_status;
pub const opencdm_session_update = c.opencdm_session_update;
pub const opencdm_session_close = c.opencdm_session_close;

pub const GstCipher = extern struct {
    mode: c_int,
    crypt: u32,
    skip: u32,
};

pub const GstDecryptInput = extern struct {
    kid: ?[*]const u8,
    kid_size: usize,
    iv: ?[*]const u8,
    iv_size: usize,
    data: ?[*]u8,
    size: usize,
    subs: ?[*]const cenc.Subsample,
    count: usize,
    cipher: GstCipher,
};

const Probe = struct {
    challenges: usize = 0,
    message: [256]u8 = undefined,
    len: usize = 0,
    updates: usize = 0,
    done: usize = 0,

    fn onChallenge(_: ?*c.OpenCDMSession, data: ?*anyopaque, _: [*c]const u8, challenge: [*c]const u8, length: u16) callconv(.c) void {
        const p: *Probe = @ptrCast(@alignCast(data));
        p.challenges += 1;
        p.len = @min(length, p.message.len);
        @memcpy(p.message[0..p.len], challenge[0..p.len]);
    }

    fn onKey(_: ?*c.OpenCDMSession, data: ?*anyopaque, _: [*c]const u8, _: u8) callconv(.c) void {
        const p: *Probe = @ptrCast(@alignCast(data));
        p.updates += 1;
    }

    fn onDone(_: ?*const c.OpenCDMSession, data: ?*anyopaque) callconv(.c) void {
        const p: *Probe = @ptrCast(@alignCast(data));
        p.done += 1;
    }
};

test "a clearkey session asks for its keys, takes a license and decrypts a sample" {
    try std.testing.expectEqual(@as(c.OpenCDMError, c.ERROR_NONE), opencdm_is_type_supported("org.w3.clearkey", "video/mp4; codecs=\"avc1.64001f\""));
    try std.testing.expectEqual(@as(c.OpenCDMError, c.ERROR_KEYSYSTEM_NOT_SUPPORTED), opencdm_is_type_supported("com.example.drm", ""));
    const sys = opencdm_create_system("org.w3.clearkey").?;
    defer _ = opencdm_destruct_system(sys);
    var probe: Probe = .{};
    var cbs: c.OpenCDMSessionCallbacks = .{ .process_challenge_callback = Probe.onChallenge, .key_update_callback = Probe.onKey, .keys_updated_callback = Probe.onDone };
    const init = "{\"kids\":[\"AAECAwQFBgcICQoLDA0ODw\"]}";
    var session: ?*c.OpenCDMSession = null;
    try std.testing.expectEqual(@as(c.OpenCDMError, c.ERROR_NONE), opencdm_construct_session(sys, c.Temporary, "keyids", init, init.len, null, 0, &cbs, &probe, &session));
    try std.testing.expectEqual(@as(usize, 1), probe.challenges);
    try std.testing.expectStringStartsWith(probe.message[0..probe.len], "0:Type:{\"kids\":[\"AAECAwQFBgcICQoLDA0ODw\"]");
    const kid = [_]u8{ 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15 };
    try std.testing.expectEqual(@as(c.KeyStatus, c.StatusPending), opencdm_session_status(session, &kid, 16));
    try std.testing.expectEqual(@as(?*c.OpenCDMSession, null), opencdm_get_system_session(sys, &kid, 16, 0));
    const lic = "{\"keys\":[{\"kty\":\"oct\",\"kid\":\"AAECAwQFBgcICQoLDA0ODw\",\"k\":\"EBESExQVFhcYGRobHB0eHw\"}]}";
    try std.testing.expectEqual(@as(c.OpenCDMError, c.ERROR_NONE), opencdm_session_update(session, lic, lic.len));
    try std.testing.expectEqual(@as(usize, 1), probe.updates);
    try std.testing.expectEqual(@as(usize, 1), probe.done);
    try std.testing.expectEqual(@as(c.KeyStatus, c.Usable), opencdm_session_status(session, &kid, 16));
    const held = opencdm_get_system_session(sys, &kid, 16, 10).?;
    try std.testing.expectEqual(session, held);
    _ = opencdm_destruct_session(held);
    _ = opencdm_session_close(session);
    try std.testing.expectEqual(@as(?*c.OpenCDMSession, null), opencdm_get_system_session(sys, &kid, 16, 0));
    _ = opencdm_destruct_session(session);
}

test {
    _ = cenc;
    _ = clearkey;
    _ = widevine;
}

pub const std_options: @import("std").Options = .{ .signal_stack_size = null };
