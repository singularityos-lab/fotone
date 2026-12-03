const std = @import("std");
pub const Status = c_int;
pub const Display = ?*anyopaque;
pub const Id = u32;
pub const invalid: Id = 0xffffffff;
pub const rt_yuv420: u32 = 0x1;
pub const progressive: c_int = 0x1;
pub const fourcc_nv12: u32 = 0x3231564E;

pub const pic_invalid: u32 = 0x1;
pub const pic_short_term: u32 = 0x8;

pub const Picture = extern struct {
    picture_id: Id = invalid,
    frame_idx: u32 = 0,
    flags: u32 = pic_invalid,
    top_order: i32 = 0,
    bottom_order: i32 = 0,
    reserved: [4]u32 = .{ 0, 0, 0, 0 },
};

pub const Sequence = extern struct {
    seq_parameter_set_id: u8 = 0,
    level_idc: u8 = 0,
    intra_period: u32 = 0,
    intra_idr_period: u32 = 0,
    ip_period: u32 = 0,
    bits_per_second: u32 = 0,
    max_num_ref_frames: u32 = 0,
    picture_width_in_mbs: u16 = 0,
    picture_height_in_mbs: u16 = 0,
    seq_fields: u32 = 0,
    bit_depth_luma_minus8: u8 = 0,
    bit_depth_chroma_minus8: u8 = 0,
    num_ref_frames_in_pic_order_cnt_cycle: u8 = 0,
    offset_for_non_ref_pic: i32 = 0,
    offset_for_top_to_bottom_field: i32 = 0,
    offset_for_ref_frame: [256]i32 = @splat(0),
    frame_cropping_flag: u8 = 0,
    frame_crop_left_offset: u32 = 0,
    frame_crop_right_offset: u32 = 0,
    frame_crop_top_offset: u32 = 0,
    frame_crop_bottom_offset: u32 = 0,
    vui_parameters_present_flag: u8 = 0,
    vui_fields: u32 = 0,
    aspect_ratio_idc: u8 = 0,
    sar_width: u32 = 0,
    sar_height: u32 = 0,
    num_units_in_tick: u32 = 0,
    time_scale: u32 = 0,
    reserved: [4]u32 = .{ 0, 0, 0, 0 },
};

pub const PictureParams = extern struct {
    curr: Picture = .{},
    refs: [16]Picture = @splat(.{}),
    coded_buf: Id = invalid,
    pic_parameter_set_id: u8 = 0,
    seq_parameter_set_id: u8 = 0,
    last_picture: u8 = 0,
    frame_num: u16 = 0,
    pic_init_qp: u8 = 0,
    num_ref_idx_l0_active_minus1: u8 = 0,
    num_ref_idx_l1_active_minus1: u8 = 0,
    chroma_qp_index_offset: i8 = 0,
    second_chroma_qp_index_offset: i8 = 0,
    pic_fields: u32 = 0,
    reserved: [4]u32 = .{ 0, 0, 0, 0 },
};

pub const Slice = extern struct {
    macroblock_address: u32 = 0,
    num_macroblocks: u32 = 0,
    macroblock_info: Id = invalid,
    slice_type: u8 = 0,
    pic_parameter_set_id: u8 = 0,
    idr_pic_id: u16 = 0,
    pic_order_cnt_lsb: u16 = 0,
    delta_pic_order_cnt_bottom: i32 = 0,
    delta_pic_order_cnt: [2]i32 = .{ 0, 0 },
    direct_spatial_mv_pred_flag: u8 = 0,
    num_ref_idx_active_override_flag: u8 = 0,
    num_ref_idx_l0_active_minus1: u8 = 0,
    num_ref_idx_l1_active_minus1: u8 = 0,
    ref_list0: [32]Picture = @splat(.{}),
    ref_list1: [32]Picture = @splat(.{}),
    luma_log2_weight_denom: u8 = 0,
    chroma_log2_weight_denom: u8 = 0,
    luma_weight_l0_flag: u8 = 0,
    luma_weight_l0: [32]i16 = @splat(0),
    luma_offset_l0: [32]i16 = @splat(0),
    chroma_weight_l0_flag: u8 = 0,
    chroma_weight_l0: [32][2]i16 = @splat(.{ 0, 0 }),
    chroma_offset_l0: [32][2]i16 = @splat(.{ 0, 0 }),
    luma_weight_l1_flag: u8 = 0,
    luma_weight_l1: [32]i16 = @splat(0),
    luma_offset_l1: [32]i16 = @splat(0),
    chroma_weight_l1_flag: u8 = 0,
    chroma_weight_l1: [32][2]i16 = @splat(.{ 0, 0 }),
    chroma_offset_l1: [32][2]i16 = @splat(.{ 0, 0 }),
    cabac_init_idc: u8 = 0,
    slice_qp_delta: i8 = 0,
    disable_deblocking_filter_idc: u8 = 0,
    slice_alpha_c0_offset_div2: i8 = 0,
    slice_beta_offset_div2: i8 = 0,
    reserved: [4]u32 = .{ 0, 0, 0, 0 },
};

pub const ImageFormat = extern struct { fourcc: u32, byte_order: u32, bits_per_pixel: u32, depth: u32, masks: [4]u32, reserved: [4]u32 };

pub const Image = extern struct {
    image_id: Id,
    format: ImageFormat,
    buf: Id,
    width: u16,
    height: u16,
    data_size: u32,
    num_planes: u32,
    pitches: [3]u32,
    offsets: [3]u32,
    num_palette_entries: i32,
    entry_bytes: i32,
    component_order: [4]i8,
    reserved: [4]u32,
};

pub const Segment = extern struct {
    size: u32,
    bit_offset: u32,
    status: u32,
    reserved: u32,
    buf: ?[*]u8,
    next: ?*Segment,
    va_reserved: [4]u32,
};

pub const Attrib = extern struct { kind: c_int, value: u32 };

const Encoder = struct {
    recon: [2]Id,
    coded: Id,
    width: u32,
    height: u32,
    mb_w: u16,
    mb_h: u16,
    fps: u32,
    bitrate: u32,
    frame_num: u32 = 0,
    idr_id: u16 = 0,
    current: usize = 0,
    has_ref: bool = false,
};

pub fn macroblocks(pixels: u32) u16 {
    return @intCast((pixels + 15) / 16);
}

extern fn fotone_vaenc_level(u16, u16) u8;
extern fn fotone_vaenc_sequence_params(*Sequence, u32, u32, u16, u16, u32, u32) void;
extern fn fotone_vaenc_picture_params(*PictureParams, Id, Id, Id, u16, bool, bool) void;
extern fn fotone_vaenc_slice_params(*Slice, *const PictureParams, u32, u16, bool) void;

comptime {
    std.debug.assert(@sizeOf(Sequence) == 1132 and @offsetOf(Sequence, "time_scale") == 1112);
    std.debug.assert(@sizeOf(PictureParams) == 648 and @offsetOf(PictureParams, "pic_fields") == 628);
    std.debug.assert(@offsetOf(PictureParams, "refs") == 36);
    std.debug.assert(@sizeOf(Slice) == 3140 and @offsetOf(Slice, "ref_list1") == 1188);
    std.debug.assert(@offsetOf(Slice, "ref_list0") == 36 and @sizeOf(Picture) == 36);
}

pub fn level(mb_w: u16, mb_h: u16) u8 {
    return fotone_vaenc_level(mb_w, mb_h);
}

pub fn sequence(e: *const Encoder) Sequence {
    var out: Sequence = undefined;
    fotone_vaenc_sequence_params(&out, e.width, e.height, e.mb_w, e.mb_h, e.bitrate, e.fps);
    return out;
}

pub fn picture(e: *const Encoder, idr: bool) PictureParams {
    var out: PictureParams = undefined;
    const previous = if (!idr and e.has_ref) e.recon[1 - e.current] else invalid;
    fotone_vaenc_picture_params(&out, e.recon[e.current], previous, e.coded,
        @intCast(e.frame_num), idr, e.has_ref);
    return out;
}

pub fn slice(e: *const Encoder, idr: bool, pic: *const PictureParams) Slice {
    var out: Slice = undefined;
    fotone_vaenc_slice_params(&out, pic, @as(u32, e.mb_w) * e.mb_h, e.idr_id, idr);
    return out;
}

pub fn check(status: Status) !void {
    if (status != 0) return error.Va;
}

extern fn fotone_vaenc_open(u32, u32, u32, u32) ?*anyopaque;

pub const Pixels = extern struct {
    chroma: usize,
    pitch_y: usize,
    pitch_uv: usize,
    width: usize,
    height: usize,
    left: usize = 0,
    top: usize = 0,
    stride_y: usize,
    stride_u: usize,
    stride_v: usize,
};

extern fn fotone_va_upload_nv12([*]u8, [*]const u8, [*]const u8, [*]const u8, *Pixels) void;

pub fn toNv12(dst: [*]u8, pitch_y: usize, pitch_uv: usize, uv_offset: usize, width: usize, height: usize, y: [*]const u8, stride_y: usize, u: [*]const u8, stride_u: usize, v: [*]const u8, stride_v: usize) void {
    var plane: Pixels = .{
        .chroma = uv_offset, .pitch_y = pitch_y, .pitch_uv = pitch_uv,
        .width = width, .height = height, .stride_y = stride_y,
        .stride_u = stride_u, .stride_v = stride_v,
    };
    fotone_va_upload_nv12(dst, y, u, v, &plane);
}

extern fn fotone_vaenc_has_parameter_sets([*]const u8, usize) bool;

pub fn hasParameterSets(stream: []const u8) bool {
    return fotone_vaenc_has_parameter_sets(stream.ptr, stream.len);
}

test "the parameter structs match the libva 2.23 layout" {
    try std.testing.expectEqual(@as(usize, 36), @sizeOf(Picture));
    try std.testing.expectEqual(@as(usize, 1132), @sizeOf(Sequence));
    try std.testing.expectEqual(@as(usize, 648), @sizeOf(PictureParams));
    try std.testing.expectEqual(@as(usize, 3140), @sizeOf(Slice));
    try std.testing.expectEqual(@as(usize, 120), @sizeOf(Image));
    try std.testing.expectEqual(@as(usize, 48), @sizeOf(Segment));
}

test "odd sizes are cropped to whole macroblocks" {
    var e: Encoder = undefined;
    e.bitrate = 1_000_000;
    e.width = 1280;
    e.height = 722;
    e.mb_w = macroblocks(e.width);
    e.mb_h = macroblocks(e.height);
    e.fps = 30;
    const s = sequence(&e);
    try std.testing.expectEqual(@as(u16, 80), s.picture_width_in_mbs);
    try std.testing.expectEqual(@as(u16, 46), s.picture_height_in_mbs);
    try std.testing.expectEqual(@as(u8, 1), s.frame_cropping_flag);
    try std.testing.expectEqual(@as(u32, 7), s.frame_crop_bottom_offset);
    try std.testing.expectEqual(@as(u8, 41), s.level_idc);
    try std.testing.expectEqual(@as(u8, 31), level(80, 45));
    try std.testing.expectEqual(@as(u8, 41), level(120, 68));
}

test "P frames reference the previous reconstruction" {
    var e: Encoder = undefined;
    e.coded = 5;
    e.idr_id = 0;
    e.recon = .{ 10, 11 };
    e.current = 1;
    e.frame_num = 3;
    e.has_ref = true;
    e.mb_w = 2;
    e.mb_h = 2;
    const p = picture(&e, false);
    try std.testing.expectEqual(@as(Id, 11), p.curr.picture_id);
    try std.testing.expectEqual(@as(Id, 10), p.refs[0].picture_id);
    try std.testing.expectEqual(pic_short_term, p.refs[0].flags);
    const s = slice(&e, false, &p);
    try std.testing.expectEqual(@as(u8, 0), s.slice_type);
    try std.testing.expectEqual(@as(Id, 10), s.ref_list0[0].picture_id);
    try std.testing.expectEqual(@as(u32, 4), s.num_macroblocks);
}

test "I420 planes interleave into NV12" {
    const y = [_]u8{ 1, 2, 3, 4, 5, 6, 7, 8 };
    const u = [_]u8{ 20, 21 };
    const v = [_]u8{ 30, 31 };
    var dst: [16]u8 = @splat(0);
    toNv12(&dst, 4, 4, 8, 4, 2, &y, 4, &u, 2, &v, 2);
    try std.testing.expectEqualSlices(u8, &.{ 1, 2, 3, 4, 5, 6, 7, 8, 20, 30, 21, 31 }, dst[0..12]);
}

test "streams without parameter sets are refused" {
    try std.testing.expect(hasParameterSets(&.{ 0, 0, 0, 1, 0x67, 1, 0, 0, 1, 0x68, 2, 0, 0, 1, 0x65 }));
    try std.testing.expect(!hasParameterSets(&.{ 0, 0, 0, 1, 0x65, 1, 2 }));
}

test "the encoder declines when no device can encode" {
    if (std.c.dlopen("libva.so.2", .{ .LAZY = true }) != null) return error.SkipZigTest;
    try std.testing.expect(fotone_vaenc_open(640, 480, 30, 1_000_000) == null);
}
