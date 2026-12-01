const bytecode = @import("bytecode.zig");
const hid = @import("hid.zig");
const media = @import("media.zig");
const vaenc = @import("vaenc.zig");
const vadec = @import("vadec.zig");
const net = @import("net");
const webgpu = @import("webgpu");

comptime {
    _ = bytecode;
    _ = hid;
    _ = media;
    _ = vaenc;
    _ = vadec;
    _ = net;
    _ = webgpu;
}

test {
    _ = bytecode;
    _ = hid;
    _ = media;
    _ = vaenc;
    _ = vadec;
    _ = net;
    _ = webgpu;
}

pub const std_options: @import("std").Options = .{ .signal_stack_size = null };
