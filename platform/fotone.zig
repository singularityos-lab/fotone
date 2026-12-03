test {
    _ = @import("screen-test.zig");
    _ = @import("toplevel-test.zig");
    _ = @import("view-test.zig");
    _ = @import("display-test.zig");
}

pub const std_options: @import("std").Options = .{ .signal_stack_size = null };
