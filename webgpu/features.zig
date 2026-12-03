const std = @import("std");
const wk = @import("wk.zig").c;

extern fn fotone_webgpu_feature_name(wk.WGPUFeatureName) [*:0]const u8;

test "feature names follow the specification spelling" {
    try std.testing.expectEqualStrings("texture-compression-bc-sliced-3d", std.mem.span(fotone_webgpu_feature_name(wk.WGPUFeatureName_TextureCompressionBCSliced3D)));
    try std.testing.expectEqualStrings("", std.mem.span(fotone_webgpu_feature_name(wk.WGPUFeatureName_Undefined)));
}
