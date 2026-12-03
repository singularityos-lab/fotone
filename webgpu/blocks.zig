const std = @import("std");

pub const DEALLOCATING: i32 = 0x0001;
pub const REFCOUNT_MASK: i32 = 0xfffe;
pub const NEEDS_FREE: i32 = 1 << 24;
pub const HAS_COPY_DISPOSE: i32 = 1 << 25;
pub const IS_GLOBAL: i32 = 1 << 28;

extern var _NSConcreteMallocBlock: [32]?*anyopaque;
extern var _NSConcreteStackBlock: [32]?*anyopaque;
extern var _NSConcreteGlobalBlock: [32]?*anyopaque;

pub const Descriptor = extern struct {
    reserved: usize,
    size: usize,
    copy: ?*const fn (dst: *anyopaque, src: *const anyopaque) callconv(.c) void,
    dispose: ?*const fn (src: *const anyopaque) callconv(.c) void,
};

pub const Literal = extern struct {
    isa: ?*anyopaque,
    flags: i32,
    reserved: i32,
    invoke: ?*const anyopaque,
    descriptor: *const Descriptor,
};

pub extern fn _Block_copy(arg: ?*const anyopaque) ?*anyopaque;
pub extern fn _Block_release(arg: ?*const anyopaque) void;

pub fn invoke(comptime F: type, block: *const anyopaque) *const F {
    const b: *const Literal = @ptrCast(@alignCast(block));
    return @ptrCast(@alignCast(b.invoke.?));
}

pub fn Closure(comptime Ctx: type, comptime run: fn (*Ctx) void) type {
    return extern struct {
        literal: Literal,
        ctx: [@sizeOf(Ctx)]u8 align(@alignOf(Ctx)),

        const Self = @This();

        fn context(self: *Self) *Ctx {
            return @ptrCast(&self.ctx);
        }

        fn call(self: *Self) callconv(.c) void {
            run(self.context());
        }

        fn dispose(p: *const anyopaque) callconv(.c) void {
            const self: *Self = @ptrCast(@alignCast(@constCast(p)));
            if (@hasDecl(Ctx, "deinit")) self.context().deinit();
        }

        const descriptor = Descriptor{ .reserved = 0, .size = @sizeOf(Self), .copy = null, .dispose = dispose };

        pub fn create(ctx: Ctx) ?*Self {
            const mem = std.c.malloc(@sizeOf(Self)) orelse return null;
            const self: *Self = @ptrCast(@alignCast(mem));
            self.* = .{
                .literal = .{ .isa = @ptrCast(&_NSConcreteMallocBlock), .flags = NEEDS_FREE | HAS_COPY_DISPOSE | 2, .reserved = 0, .invoke = @ptrCast(&call), .descriptor = &descriptor },
                .ctx = undefined,
            };
            self.context().* = ctx;
            return self;
        }
    };
}

pub fn ClosureWith(comptime Ctx: type, comptime Arg: type, comptime run: fn (*Ctx, Arg) void) type {
    return extern struct {
        literal: Literal,
        ctx: [@sizeOf(Ctx)]u8 align(@alignOf(Ctx)),

        const Self = @This();

        fn context(self: *Self) *Ctx {
            return @ptrCast(&self.ctx);
        }

        fn call(self: *Self, arg: Arg) callconv(.c) void {
            run(self.context(), arg);
        }

        fn dispose(p: *const anyopaque) callconv(.c) void {
            const self: *Self = @ptrCast(@alignCast(@constCast(p)));
            if (@hasDecl(Ctx, "deinit")) self.context().deinit();
        }

        const descriptor = Descriptor{ .reserved = 0, .size = @sizeOf(Self), .copy = null, .dispose = dispose };

        pub fn create(ctx: Ctx) ?*Self {
            const mem = std.c.malloc(@sizeOf(Self)) orelse return null;
            const self: *Self = @ptrCast(@alignCast(mem));
            self.* = .{
                .literal = .{ .isa = @ptrCast(&_NSConcreteMallocBlock), .flags = NEEDS_FREE | HAS_COPY_DISPOSE | 2, .reserved = 0, .invoke = @ptrCast(&call), .descriptor = &descriptor },
                .ctx = undefined,
            };
            self.context().* = ctx;
            return self;
        }
    };
}

var disposed: usize = 0;

fn countDispose(_: *const anyopaque) callconv(.c) void {
    disposed += 1;
}

test "malloc blocks are reference counted" {
    const desc = Descriptor{ .reserved = 0, .size = @sizeOf(Literal), .copy = null, .dispose = countDispose };
    const mem = std.c.malloc(@sizeOf(Literal)).?;
    const b: *Literal = @ptrCast(@alignCast(mem));
    b.* = .{ .isa = @ptrCast(&_NSConcreteMallocBlock), .flags = NEEDS_FREE | HAS_COPY_DISPOSE | 2, .reserved = 0, .invoke = null, .descriptor = &desc };
    disposed = 0;
    const c = _Block_copy(b);
    try std.testing.expect(c == @as(?*anyopaque, b));
    _Block_release(b);
    try std.testing.expectEqual(@as(usize, 0), disposed);
    _Block_release(c);
    try std.testing.expectEqual(@as(usize, 1), disposed);
}

test "stack blocks are moved to the heap" {
    const desc = Descriptor{ .reserved = 0, .size = @sizeOf(Literal), .copy = null, .dispose = countDispose };
    var b = Literal{ .isa = @ptrCast(&_NSConcreteStackBlock), .flags = HAS_COPY_DISPOSE, .reserved = 0, .invoke = null, .descriptor = &desc };
    disposed = 0;
    const c = _Block_copy(&b).?;
    try std.testing.expect(c != @as(*anyopaque, &b));
    const h: *Literal = @ptrCast(@alignCast(c));
    try std.testing.expect(h.flags & NEEDS_FREE != 0);
    _Block_release(c);
    try std.testing.expectEqual(@as(usize, 1), disposed);
}

const Counter = extern struct {
    n: *u32,

    fn bump(self: *Counter) void {
        self.n.* += 1;
    }
};

test "closures run through the block invoke pointer" {
    var n: u32 = 0;
    const C = Closure(Counter, Counter.bump);
    const b = C.create(.{ .n = &n }).?;
    invoke(fn (*anyopaque) callconv(.c) void, b)(b);
    invoke(fn (*anyopaque) callconv(.c) void, b)(b);
    _Block_release(b);
    try std.testing.expectEqual(@as(u32, 2), n);
}
