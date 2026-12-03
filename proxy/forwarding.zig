const std = @import("std");
const c = @import("c.zig").c;

const Unwrap = *const fn (?*anyopaque) callconv(.c) ?*anyopaque;
const Theme = *const fn (?*anyopaque, [*c]c.GValue) callconv(.c) void;
const Ephemeral = *const fn (?*anyopaque) callconv(.c) bool;
const DropIcon = *const fn (?*anyopaque) callconv(.c) void;

comptime {
    if (@sizeOf(c.GValue) != 24 or @alignOf(c.GValue) != 8 or @offsetOf(c.GValue, "data") != 8 or
        c.G_TYPE_OBJECT != 80 or c.G_PARAM_CONSTRUCT_ONLY != 8)
        @compileError("Unexpected GLib GValue ABI");
}

extern fn fotone_proxy_write_property(?*c.GObject, [*:0]const u8, [*c]const c.GValue, [*c]c.GParamSpec, c.guint, [*][*c]const u8, [*]c.GValue, c.GType, Unwrap, bool) c.guint;
extern fn fotone_proxy_read_property([*c]c.GObject, ?*c.GObject, [*:0]const u8, [*c]c.GValue, bool, Unwrap, Theme, ?Ephemeral) void;
extern fn fotone_proxy_notify_property(?*anyopaque, *c.GParamSpec, [*]const [*:0]const u8, usize, DropIcon) void;
extern fn fotone_proxy_build_engine(c.GType, ?*anyopaque, c.guint, [*][*c]const u8, [*]c.GValue) ?*c.GObject;
extern fn fotone_proxy_clear_properties([*]c.GValue, c.guint) void;
extern fn fotone_proxy_best_icon(*c.WebKitImageList) ?*c.WebKitImage;

pub const write = fotone_proxy_write_property;
pub const read = fotone_proxy_read_property;
pub const notify = fotone_proxy_notify_property;
pub const build = fotone_proxy_build_engine;
pub const clear = fotone_proxy_clear_properties;
pub const bestIcon = fotone_proxy_best_icon;

extern fn fotone_proxy_relay_signal(?*anyopaque, c.GType, c.GType, c.guint, c.guint, [*c]const c.GValue, [*c]c.GValue, c.GType, bool, Unwrap, Unwrap, *[8]c.GValue, *c.GValue) void;

pub fn relay(view: ?*anyopaque, engine_type: c.GType, proxy_type: c.GType, id: c.guint, count: c.guint, source: [*c]const c.GValue, result: [*c]c.GValue, event_type: c.GType, create: bool, wrap: Unwrap, unwrap: Unwrap) void {
    var args = std.mem.zeroes([8]c.GValue);
    var out = std.mem.zeroes(c.GValue);
    fotone_proxy_relay_signal(view, engine_type, proxy_type, id, count, source, result, event_type, create, wrap, unwrap, &args, &out);
}

const Marshal = *const fn (?*c.GClosure, [*c]c.GValue, c.guint, [*c]const c.GValue, c.gpointer, c.gpointer) callconv(.c) void;
const Notify = *const fn (?*c.GObject, ?*c.GParamSpec, c.gpointer) callconv(.c) void;

extern fn fotone_proxy_connect_relays(*c.GObject, ?*anyopaque, c.GType, [*]const ?[*:0]const u8, [*]c.guint, usize, Marshal, Notify) void;

pub const connect = fotone_proxy_connect_relays;
