const options = @import("options");
const view = if (options.gtk3) @import("view3.zig") else @import("view.zig");

test {
    _ = @import("engine");
    _ = @import("gtkonly.zig");
    _ = view;
    if (options.gtk3) {
        _ = @import("legacy.zig");
        _ = @import("legacy3.zig");
    }
}

pub const std_options: @import("std").Options = .{ .signal_stack_size = null };
