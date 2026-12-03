const std = @import("std");

pub const c = @cImport({
    @cDefine("WGPU_SKIP_DECLARATIONS", "1");
    @cInclude("dawn/webgpu.h");
});

pub const STRLEN = std.math.maxInt(usize);

extern fn fotone_webgpu_dawn_available() bool;
extern fn fotone_webgpu_dawn_symbol([*:0]const u8) ?*const anyopaque;

pub fn available() bool {
    return fotone_webgpu_dawn_available();
}

pub fn Proc(comptime name: []const u8) type {
    return @typeInfo(@field(c, "WGPUProc" ++ name[4..])).optional.child;
}

pub fn proc(comptime name: []const u8) Proc(name) {
    const S = struct {
        const symbol = name;
        var p = std.atomic.Value(?*const anyopaque).init(null);
    };
    if (S.p.load(.acquire)) |p| return @ptrCast(@alignCast(p));
    const p = fotone_webgpu_dawn_symbol(name ++ "\x00") orelse std.debug.panic("dawn has no {s}", .{name});
    S.p.store(p, .release);
    return @ptrCast(@alignCast(p));
}

pub fn str(s: ?[*:0]const u8) c.WGPUStringView {
    return .{ .data = s, .length = STRLEN };
}

pub fn slice(v: c.WGPUStringView) []const u8 {
    const d = v.data orelse return "";
    if (v.length == STRLEN) return std.mem.span(@as([*:0]const u8, @ptrCast(d)));
    return d[0..v.length];
}
