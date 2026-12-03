const std = @import("std");
const wk = @import("wk.zig").c;
const c = @import("dawn.zig").c;

fn Pair(comptime T: type) type {
    return struct { from: u32, to: T };
}

fn table(comptime src: type, comptime dst: type, comptime prefix: []const u8, comptime T: type) []const Pair(T) {
    @setEvalBranchQuota(2000000);
    comptime var out: []const Pair(T) = &.{};
    inline for (@typeInfo(src).@"struct".decls) |d| {
        if (comptime std.mem.startsWith(u8, d.name, prefix ++ "_") and !std.mem.endsWith(u8, d.name, "_Force32") and @hasDecl(dst, d.name)) {
            const a = @field(src, d.name);
            const b = @field(dst, d.name);
            if (@TypeOf(a) != type and @TypeOf(b) != type) out = out ++ .{Pair(T){ .from = @intCast(a), .to = @intCast(b) }};
        }
    }
    return out;
}

pub fn Dawn(comptime name: []const u8) type {
    return @field(c, name);
}

pub fn to(comptime name: []const u8, v: anytype) Dawn(name) {
    const t = comptime table(wk, c, name, Dawn(name));
    const x: u32 = @intCast(v);
    inline for (t) |p| {
        if (p.from == x) return p.to;
    }
    return 0;
}

pub fn from(comptime name: []const u8, v: anytype) @field(wk, name) {
    const t = comptime table(c, wk, name, @field(wk, name));
    const x: u32 = @intCast(v);
    inline for (t) |p| {
        if (p.from == x) return p.to;
    }
    return 0;
}

pub fn binding(comptime name: []const u8, v: anytype) Dawn(name) {
    if (v == 0) return @field(c, name ++ "_BindingNotUsed");
    return to(name, v);
}

pub fn optionalBool(o: anytype) c.WGPUOptionalBool {
    if (!o.engaged) return c.WGPUOptionalBool_Undefined;
    return if (o.value != 0) c.WGPUOptionalBool_True else c.WGPUOptionalBool_False;
}

extern fn fotone_webgpu_limits_to(*const wk.WGPULimits, *c.WGPULimits) void;
extern fn fotone_webgpu_limits_from(*const c.WGPULimits, *wk.WGPULimits) void;

comptime {
    const lead = @offsetOf(c.WGPULimits, "maxTextureDimension1D");
    for (@typeInfo(wk.WGPULimits).@"struct".fields) |field| {
        if (@hasField(c.WGPULimits, field.name) and
            @offsetOf(c.WGPULimits, field.name) != @offsetOf(wk.WGPULimits, field.name) + lead)
            @compileError("Dawn and WebKit have different common limit layouts");
    }
    const last = @offsetOf(wk.WGPULimits, "maxComputeWorkgroupsPerDimension") + @sizeOf(u32);
    if (@offsetOf(c.WGPULimits, "maxImmediateSize") != last + lead or
        @offsetOf(wk.WGPULimits, "maxStorageBuffersInFragmentStage") != last)
        @compileError("WebGPU limit records no longer place extensions after the common limits");
}

pub fn limits(l: *const wk.WGPULimits) c.WGPULimits {
    var out: c.WGPULimits = undefined;
    fotone_webgpu_limits_to(l, &out);
    return out;
}

pub fn limitsBack(l: *const c.WGPULimits) wk.WGPULimits {
    var out: wk.WGPULimits = undefined;
    fotone_webgpu_limits_from(l, &out);
    return out;
}

extern fn fotone_webgpu_texture_format(wk.WGPUTextureFormat) c.WGPUTextureFormat;
extern fn fotone_webgpu_texture_format_from(c.WGPUTextureFormat) wk.WGPUTextureFormat;

test "enums follow their names across numbering schemes" {
    try std.testing.expectEqual(@as(c.WGPUTextureFormat, c.WGPUTextureFormat_RGBA8Unorm), to("WGPUTextureFormat", wk.WGPUTextureFormat_RGBA8Unorm));
    try std.testing.expectEqual(@as(c.WGPULoadOp, c.WGPULoadOp_Clear), to("WGPULoadOp", wk.WGPULoadOp_Clear));
    try std.testing.expectEqual(@as(c.WGPUCompareFunction, c.WGPUCompareFunction_Greater), to("WGPUCompareFunction", wk.WGPUCompareFunction_Greater));
    try std.testing.expectEqual(@as(c.WGPUBufferBindingType, c.WGPUBufferBindingType_BindingNotUsed), binding("WGPUBufferBindingType", wk.WGPUBufferBindingType_Undefined));
    try std.testing.expectEqual(@as(c.WGPUBufferBindingType, c.WGPUBufferBindingType_Storage), binding("WGPUBufferBindingType", wk.WGPUBufferBindingType_Storage));
    try std.testing.expectEqual(@as(wk.WGPUFeatureName, wk.WGPUFeatureName_Depth32FloatStencil8), from("WGPUFeatureName", c.WGPUFeatureName_Depth32FloatStencil8));
    const to_dawn = comptime table(wk, c, "WGPUTextureFormat", c.WGPUTextureFormat);
    for (to_dawn) |format| {
        try std.testing.expectEqual(format.to, fotone_webgpu_texture_format(format.from));
    }
    const to_webkit = comptime table(c, wk, "WGPUTextureFormat", wk.WGPUTextureFormat);
    for (to_webkit) |format| {
        try std.testing.expectEqual(format.to, fotone_webgpu_texture_format_from(format.from));
    }
}
