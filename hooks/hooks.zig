const net = @import("net");

comptime {
    _ = net;
}

test {
    _ = @import("tests/media.zig");
    _ = @import("tests/vaenc.zig");
    _ = @import("tests/vadec.zig");
    _ = net;
}

pub const std_options: @import("std").Options = .{ .signal_stack_size = null };
