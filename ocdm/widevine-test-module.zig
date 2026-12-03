const std = @import("std");

const INTERFACE = 10;

const Fn = *const anyopaque;

const Cdm = extern struct { vtbl: [*]const Fn };

const SubsampleEntry = extern struct { clear: u32, cipher: u32 };

const InputBuffer = extern struct {
    data: [*]const u8,
    data_size: u32,
    scheme: u32,
    key_id: [*]const u8,
    key_id_size: u32,
    pad0: u32 = 0,
    iv: [*]const u8,
    iv_size: u32,
    pad1: u32 = 0,
    subsamples: ?[*]const SubsampleEntry,
    num_subsamples: u32,
    pad2: u32 = 0,
    crypt: u32,
    skip: u32,
    timestamp: i64 = 0,
};

const KeyInformation = extern struct {
    key_id: [*]const u8,
    key_id_size: u32,
    status: u32,
    system_code: u32,
};

const S_SUCCESS = 0;
const S_NO_KEY = 2;

const Host = extern struct { vtbl: *const [20]Fn };
const Buf = opaque {};
const Block = opaque {};
var test_host: ?*Host = null;

fn Ret(comptime f: anytype) type {
    return @typeInfo(@TypeOf(f)).@"fn".return_type.?;
}

const Fake = struct {
    cdm: Cdm = .{ .vtbl = &VT },
    key: [16]u8 = .{0x5a} ** 16,
    usable: bool = false,

    fn h() *Host {
        return test_host.?;
    }
    fn hostCall(comptime idx: usize, comptime F: type, args: anytype) void {
        const host = h();
        const f: *const F = @ptrCast(@alignCast(host.vtbl[idx]));
        @call(.auto, f, .{host} ++ args);
    }
    fn initialize(_: *Cdm, _: bool, _: bool, _: bool) callconv(.c) void {
        hostCall(3, fn (*Host, bool) callconv(.c) void, .{true});
    }
    fn create(_: *Cdm, id: u32, _: u32, _: u32, _: [*]const u8, _: u32) callconv(.c) void {
        hostCall(5, fn (*Host, u32, ?[*]const u8, u32) callconv(.c) void, .{ id, "abc123", 6 });
        hostCall(8, fn (*Host, [*]const u8, u32, u32, [*]const u8, u32) callconv(.c) void, .{ "abc123", 6, 0, "challenge", 9 });
    }
    fn updateSession(cdm: *Cdm, id: u32, sid: [*]const u8, sid_len: u32, _: [*]const u8, _: u32) callconv(.c) void {
        const self: *Fake = @fieldParentPtr("cdm", cdm);
        self.usable = true;
        const kid = [_]u8{7} ** 16;
        const info = [_]KeyInformation{.{ .key_id = &kid, .key_id_size = 16, .status = 0, .system_code = 0 }};
        hostCall(9, fn (*Host, [*]const u8, u32, bool, ?[*]const KeyInformation, u32) callconv(.c) void, .{ sid, sid_len, true, &info, 1 });
        hostCall(6, fn (*Host, u32) callconv(.c) void, .{id});
    }
    fn nop(_: *Cdm) callconv(.c) void {}
    fn outputMethod(object: anytype, comptime index: usize, comptime F: type, args: anytype) Ret(@as(F, undefined)) {
        const cdm: *const Cdm = @ptrCast(@alignCast(object));
        const method: *const F = @ptrCast(@alignCast(cdm.vtbl[index]));
        return @call(.auto, method, .{object} ++ args);
    }
    fn decryptBlock(cdm: *Cdm, in: *const InputBuffer, out: *Block) callconv(.c) u32 {
        const self: *Fake = @fieldParentPtr("cdm", cdm);
        if (!self.usable) return S_NO_KEY;
        const b = outputMethod(h(), 0, fn (*Host, u32) callconv(.c) ?*Buf, .{in.data_size}).?;
        const data = outputMethod(b, 2, fn (*Buf) callconv(.c) [*]u8, .{});
        for (data[0..in.data_size], in.data[0..in.data_size]) |*o, i| o.* = i ^ 0xff;
        outputMethod(b, 3, fn (*Buf, u32) callconv(.c) void, .{in.data_size});
        outputMethod(out, 0, fn (*Block, *Buf) callconv(.c) void, .{b});
        return S_SUCCESS;
    }

    const VT = blk: {
        var t = [_]Fn{@as(Fn, &nop)} ** 22;
        t[0] = &initialize;
        t[3] = &create;
        t[5] = &updateSession;
        t[9] = &decryptBlock;
        break :blk t;
    };
};

var module: Fake = .{};

export fn InitializeCdmModule_4() void {}

export fn CreateCdmInstance(
    version: c_int,
    key: [*]const u8,
    size: u32,
    getHost: *const fn (c_int, ?*anyopaque) callconv(.c) ?*Host,
    context: ?*anyopaque,
) ?*Cdm {
    if (version != INTERFACE or !std.mem.eql(u8, key[0..size], "com.widevine.alpha")) return null;
    test_host = getHost(INTERFACE, context) orelse return null;
    return &module.cdm;
}
