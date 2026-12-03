pub const wk = @import("wk.zig").c;
pub const blocks = @import("blocks.zig");
pub const features = @import("features.zig");
pub const present = @import("present.zig");

comptime {
    _ = blocks;
    _ = present;
}

test {
    _ = @import("conv.zig");
    _ = @import("wtf.zig");
    @import("std").testing.refAllDecls(@This());
}
