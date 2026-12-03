const std = @import("std");
const va = @import("vaenc.zig");

const Id = va.Id;
const invalid = va.invalid;
const Picture = va.Picture;

const MAX_REFS = 16;

pub const PictureParams = extern struct {
    curr: Picture = .{},
    refs: [16]Picture = @splat(.{}),
    width_in_mbs_minus1: u16 = 0,
    height_in_mbs_minus1: u16 = 0,
    bit_depth_luma_minus8: u8 = 0,
    bit_depth_chroma_minus8: u8 = 0,
    num_ref_frames: u8 = 0,
    seq_fields: u32 = 0,
    num_slice_groups_minus1: u8 = 0,
    slice_group_map_type: u8 = 0,
    slice_group_change_rate_minus1: u16 = 0,
    pic_init_qp_minus26: i8 = 0,
    pic_init_qs_minus26: i8 = 0,
    chroma_qp_index_offset: i8 = 0,
    second_chroma_qp_index_offset: i8 = 0,
    pic_fields: u32 = 0,
    frame_num: u16 = 0,
    reserved: [8]u32 = @splat(0),
};

pub const IqMatrix = extern struct {
    list4x4: [6][16]u8 = @splat(@splat(16)),
    list8x8: [2][64]u8 = @splat(@splat(16)),
    reserved: [4]u32 = @splat(0),
};

pub const SliceParams = extern struct {
    data_size: u32 = 0,
    data_offset: u32 = 0,
    data_flag: u32 = 0,
    data_bit_offset: u16 = 0,
    first_mb: u16 = 0,
    slice_type: u8 = 0,
    direct_spatial_mv_pred_flag: u8 = 0,
    num_ref_idx_l0_active_minus1: u8 = 0,
    num_ref_idx_l1_active_minus1: u8 = 0,
    cabac_init_idc: u8 = 0,
    slice_qp_delta: i8 = 0,
    disable_deblocking_filter_idc: u8 = 0,
    slice_alpha_c0_offset_div2: i8 = 0,
    slice_beta_offset_div2: i8 = 0,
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
    reserved: [4]u32 = @splat(0),
};

pub const Error = error{ Truncated, Unsupported, Missing, Va, OutOfMemory };

const BitCursor = extern struct {
    data: [*]const u8,
    len: usize,
    pos: usize,
};

extern fn fotone_vadec_read_bits(*BitCursor, u32) i64;
extern fn fotone_vadec_read_exp(*BitCursor) i64;
extern fn fotone_vadec_read_signed(*BitCursor, *i32) i32;
extern fn fotone_vadec_more_bits(*const BitCursor) bool;

fn bitResult(value: i64) Error!u32 {
    if (value == -1) return error.Truncated;
    if (value < 0) return error.Unsupported;
    return @intCast(value);
}

pub const Bits = struct {
    data: []const u8,
    pos: usize = 0,

    fn cursor(b: *const Bits) BitCursor {
        return .{ .data = b.data.ptr, .len = b.data.len, .pos = b.pos };
    }

    pub fn flag(b: *Bits) Error!bool {
        return try b.u(1) != 0;
    }

    pub fn u(b: *Bits, n: u6) Error!u32 {
        var state = b.cursor();
        const value = fotone_vadec_read_bits(&state, n);
        b.pos = state.pos;
        return bitResult(value);
    }

    pub fn ue(b: *Bits) Error!u32 {
        var state = b.cursor();
        const value = fotone_vadec_read_exp(&state);
        b.pos = state.pos;
        return bitResult(value);
    }

    pub fn se(b: *Bits) Error!i32 {
        var state = b.cursor();
        var value: i32 = undefined;
        const status = fotone_vadec_read_signed(&state, &value);
        b.pos = state.pos;
        if (status == -1) return error.Truncated;
        if (status != 0) return error.Unsupported;
        return value;
    }

    pub fn moreData(b: *const Bits) bool {
        const state = b.cursor();
        return fotone_vadec_more_bits(&state);
    }
};

const Unescape = extern struct {
    bytes: [*]u8,
    removed: [*]usize,
    capacity: usize,
    length: usize = 0,
    count: usize = 0,
};

extern fn fotone_vadec_unescape([*]const u8, usize, *Unescape) void;

pub fn unescape(out: []u8, nal: []const u8, removed: *std.ArrayListUnmanaged(usize), allocator: std.mem.Allocator) Error![]u8 {
    removed.clearRetainingCapacity();
    var result = Unescape{ .bytes = out.ptr, .removed = removed.items.ptr, .capacity = removed.capacity };
    fotone_vadec_unescape(nal.ptr, nal.len, &result);
    if (result.count > result.capacity) {
        try removed.ensureTotalCapacity(allocator, result.count);
        result.removed = removed.items.ptr;
        result.capacity = removed.capacity;
        fotone_vadec_unescape(nal.ptr, nal.len, &result);
    }
    removed.items.len = result.count;
    return out[0..result.length];
}

pub const Sps = extern struct {
    profile_idc: u8 = 0,
    constraint_set1: bool = false,
    level_idc: u8 = 0,
    chroma_format_idc: u32 = 1,
    bit_depth_luma_minus8: u32 = 0,
    bit_depth_chroma_minus8: u32 = 0,
    log2_max_frame_num: u8 = 4,
    poc_type: u32 = 0,
    log2_max_poc_lsb: u8 = 4,
    delta_pic_order_always_zero: bool = false,
    offset_for_non_ref_pic: i32 = 0,
    offset_for_top_to_bottom_field: i32 = 0,
    offsets_for_ref_frame: [255]i32 = @splat(0),
    num_ref_frames_in_poc_cycle: u32 = 0,
    max_num_ref_frames: u32 = 0,
    gaps_allowed: bool = false,
    width_mbs: u32 = 0,
    height_mbs: u32 = 0,
    direct_8x8_inference: bool = false,
    crop_left: u32 = 0,
    crop_right: u32 = 0,
    crop_top: u32 = 0,
    crop_bottom: u32 = 0,
    valid: bool = false,

    pub fn width(s: *const Sps) u32 {
        return s.width_mbs * 16 - 2 * (s.crop_left + s.crop_right);
    }

    pub fn height(s: *const Sps) u32 {
        return s.height_mbs * 16 - 2 * (s.crop_top + s.crop_bottom);
    }
};

extern fn fotone_vadec_parse_sps([*]const u8, usize, [*]Sps, usize) i64;

pub fn parseSps(rbsp: []const u8, out: []Sps) Error!u32 {
    return bitResult(fotone_vadec_parse_sps(rbsp.ptr, rbsp.len, out.ptr, out.len));
}

pub const Pps = extern struct {
    sps_id: u32 = 0,
    entropy_coding_mode: bool = false,
    bottom_field_pic_order_present: bool = false,
    num_ref_idx_l0_default_minus1: u32 = 0,
    num_ref_idx_l1_default_minus1: u32 = 0,
    weighted_pred: bool = false,
    weighted_bipred_idc: u32 = 0,
    pic_init_qp_minus26: i32 = 0,
    pic_init_qs_minus26: i32 = 0,
    chroma_qp_index_offset: i32 = 0,
    second_chroma_qp_index_offset: i32 = 0,
    deblocking_filter_control_present: bool = false,
    constrained_intra_pred: bool = false,
    redundant_pic_cnt_present: bool = false,
    transform_8x8_mode: bool = false,
    valid: bool = false,
};

extern fn fotone_vadec_parse_pps([*]const u8, usize, [*]Pps, usize) i64;

pub fn parsePps(rbsp: []const u8, out: []Pps) Error!u32 {
    return bitResult(fotone_vadec_parse_pps(rbsp.ptr, rbsp.len, out.ptr, out.len));
}

pub const ListOp = extern struct { idc: u32, value: u32 };
pub const Mmco = extern struct { op: u32, a: u32 = 0, b: u32 = 0 };

pub const SliceHeader = extern struct {
    nal_ref_idc: u8 = 0,
    idr: bool = false,
    first_mb: u32 = 0,
    slice_type: u32 = 0,
    pps_id: u32 = 0,
    frame_num: u32 = 0,
    idr_pic_id: u32 = 0,
    poc_lsb: u32 = 0,
    delta_poc_bottom: i32 = 0,
    delta_poc: [2]i32 = .{ 0, 0 },
    redundant_pic_cnt: u32 = 0,
    direct_spatial_mv_pred: bool = false,
    num_ref_idx_l0_active_minus1: u32 = 0,
    num_ref_idx_l1_active_minus1: u32 = 0,
    mods: [2][33]ListOp = undefined,
    mod_count: [2]usize = .{ 0, 0 },
    luma_log2_weight_denom: u32 = 0,
    chroma_log2_weight_denom: u32 = 0,
    no_output_of_prior_pics: bool = false,
    long_term_reference: bool = false,
    adaptive: bool = false,
    mmcos: [66]Mmco = undefined,
    mmco_count: usize = 0,
    cabac_init_idc: u32 = 0,
    slice_qp_delta: i32 = 0,
    disable_deblocking_filter_idc: u32 = 0,
    alpha: i32 = 0,
    beta: i32 = 0,
    header_bits: usize = 0,

    pub fn isB(h: *const SliceHeader) bool {
        return h.slice_type == 1;
    }

    pub fn isI(h: *const SliceHeader) bool {
        return h.slice_type == 2 or h.slice_type == 4;
    }
};

const SliceInput = extern struct {
    data: [*]const u8,
    length: usize,
    sequence: [*]const Sps,
    sequence_count: usize,
    picture: [*]const Pps,
    picture_count: usize,
};

extern fn fotone_vadec_parse_slice(*const SliceInput, *SliceHeader, *SliceParams) i64;

pub fn parseSlice(rbsp: []const u8, sps_set: []const Sps, pps_set: []const Pps, out_params: *SliceParams) Error!SliceHeader {
    const input = SliceInput{
        .data = rbsp.ptr, .length = rbsp.len, .sequence = sps_set.ptr, .sequence_count = sps_set.len,
        .picture = pps_set.ptr, .picture_count = pps_set.len,
    };
    var header: SliceHeader = undefined;
    const status = fotone_vadec_parse_slice(&input, &header, out_params);
    if (status == -3) return error.Missing;
    _ = try bitResult(status);
    return header;
}

pub const Frame = extern struct {
    surface: Id = invalid,
    frame_num: u32 = 0,
    frame_num_wrap: i32 = 0,
    top: i32 = 0,
    bottom: i32 = 0,
    short_term: bool = false,
    long_term: bool = false,
    long_term_idx: u32 = 0,

    pub fn poc(f: *const Frame) i32 {
        return @min(f.top, f.bottom);
    }

    pub fn reference(f: *const Frame) bool {
        return f.short_term or f.long_term;
    }


};

extern fn fotone_vadec_clear_dpb(*Dpb) void;
extern fn fotone_vadec_dpb_holds(*const Dpb, Id) bool;
extern fn fotone_vadec_wrap_dpb(*Dpb, u32, u32) void;
extern fn fotone_vadec_mark_dpb(*Dpb, *const SliceHeader, *Frame, u32) bool;
extern fn fotone_vadec_init_lists(*const Dpb, [*]Frame, [*]Frame, i32, bool) usize;

pub const Dpb = extern struct {
    frames: [MAX_REFS]Frame = @splat(.{}),
    count: usize = 0,
    max_long_term_idx: i64 = -1,

    pub fn refs(d: *Dpb) []Frame {
        return d.frames[0..d.count];
    }

    pub fn clear(d: *Dpb) void {
        fotone_vadec_clear_dpb(d);
    }

    pub fn holds(d: *const Dpb, surface: Id) bool {
        return fotone_vadec_dpb_holds(d, surface);
    }

    pub fn wrap(d: *Dpb, frame_num: u32, max_frame_num: u32) void {
        fotone_vadec_wrap_dpb(d, frame_num, max_frame_num);
    }

    pub fn mark(d: *Dpb, h: *const SliceHeader, cur: *Frame, max_refs: u32) bool {
        return fotone_vadec_mark_dpb(d, h, cur, max_refs);
    }
};

pub fn initLists(d: *Dpb, h: *const SliceHeader, cur_poc: i32, l0: []Frame, l1: []Frame) [2]usize {
    const count = fotone_vadec_init_lists(d, l0.ptr, l1.ptr, cur_poc, h.isB());
    return .{ count, if (h.isB()) count else 0 };
}

const ModifyInput = extern struct {
    state: *const Dpb,
    list: [*]Frame,
    len: usize,
    active: usize,
    mods: [*]const ListOp,
    mod_count: usize,
    current: u32,
    maximum: u32,
    scratch: [*]Frame,
};

extern fn fotone_vadec_modify_list(*ModifyInput) i32;

pub fn modifyList(d: *Dpb, list: []Frame, len: usize, active: usize, ops: []const ListOp, cur_frame_num: u32, max_frame_num: u32) Error!void {
    var scratch: [34]Frame = undefined;
    var input = ModifyInput{
        .state = d, .list = list.ptr, .len = len, .active = active, .mods = ops.ptr,
        .mod_count = ops.len, .current = cur_frame_num, .maximum = max_frame_num,
        .scratch = &scratch,
    };
    const status = fotone_vadec_modify_list(&input);
    if (status == -3) return error.Missing;
    if (status != 0) return error.Unsupported;
}

const FieldOrder = extern struct { top: i32, bottom: i32 };
extern fn fotone_vadec_compute_order(*Poc, *const Sps, *const SliceHeader, *FieldOrder) void;
extern fn fotone_vadec_reset_order(*Poc, i32) void;

pub const Poc = extern struct {
    prev_msb: i32 = 0,
    prev_lsb: i32 = 0,
    prev_frame_num_offset: i64 = 0,
    prev_frame_num: u32 = 0,

    pub fn compute(p: *Poc, sps: *const Sps, h: *const SliceHeader) [2]i32 {
        var order: FieldOrder = undefined;
        fotone_vadec_compute_order(p, sps, h, &order);
        return .{ order.top, order.bottom };
    }

    pub fn afterMmco5(p: *Poc, top: i32) void {
        fotone_vadec_reset_order(p, top);
    }
};

const NalRange = extern struct { start: usize, end: usize, next: usize };
extern fn fotone_va_next_nal([*]const u8, usize, usize, *NalRange) bool;

pub fn nextNal(data: []const u8, from: *usize) ?[]const u8 {
    var out: NalRange = undefined;
    const found = fotone_va_next_nal(data.ptr, data.len, from.*, &out);
    from.* = out.next;
    return if (found) data[out.start..out.end] else null;
}

extern fn fotone_vadec_header_offset(usize, [*]const usize, usize) usize;

pub fn headerBitOffset(header_bits: usize, removed: []const usize) u16 {
    return @intCast(fotone_vadec_header_offset(header_bits, removed.ptr, removed.len));
}

extern fn fotone_va_download_i420([*]const u8, [*]u8, [*]u8, [*]u8, *va.Pixels) void;

pub fn fromNv12(src: [*]const u8, pitch_y: usize, pitch_uv: usize, uv_offset: usize, x: usize, top: usize, width: usize, height: usize, y: [*]u8, stride_y: usize, u: [*]u8, stride_u: usize, v: [*]u8, stride_v: usize) void {
    var plane: va.Pixels = .{
        .chroma = uv_offset, .pitch_y = pitch_y, .pitch_uv = pitch_uv,
        .width = width, .height = height, .left = x, .top = top,
        .stride_y = stride_y, .stride_u = stride_u, .stride_v = stride_v,
    };
    fotone_va_download_i420(src, y, u, v, &plane);
}

test "the decode structs match the libva 2.23 layout" {
    try std.testing.expectEqual(@as(usize, 672), @sizeOf(PictureParams));
    try std.testing.expectEqual(@as(usize, 240), @sizeOf(IqMatrix));
    try std.testing.expectEqual(@as(usize, 3128), @sizeOf(SliceParams));
    try std.testing.expectEqual(@as(usize, 620), @offsetOf(PictureParams, "seq_fields"));
    try std.testing.expectEqual(@as(usize, 632), @offsetOf(PictureParams, "pic_fields"));
    try std.testing.expectEqual(@as(usize, 636), @offsetOf(PictureParams, "frame_num"));
    try std.testing.expectEqual(@as(usize, 28), @offsetOf(SliceParams, "ref_list0"));
    try std.testing.expectEqual(@as(usize, 2332), @offsetOf(SliceParams, "luma_log2_weight_denom"));
    try std.testing.expectEqual(@as(usize, 2722), @offsetOf(SliceParams, "luma_weight_l1_flag"));
}

test "exp-Golomb codes decode" {
    var b = Bits{ .data = &.{ 0b1010_0110, 0b0111_0000 } };
    try std.testing.expectEqual(@as(u32, 0), try b.ue());
    try std.testing.expectEqual(@as(u32, 1), try b.ue());
    try std.testing.expectEqual(@as(u32, 2), try b.ue());
    try std.testing.expectEqual(@as(i32, -3), try b.se());
}

test "emulation prevention bytes are removed and counted" {
    var out: [8]u8 = undefined;
    var removed: std.ArrayListUnmanaged(usize) = .empty;
    defer removed.deinit(std.testing.allocator);
    const r = try unescape(&out, &.{ 0x65, 0, 0, 3, 1, 0, 0, 3, 0 }, &removed, std.testing.allocator);
    try std.testing.expectEqualSlices(u8, &.{ 0x65, 0, 0, 1, 0, 0, 0 }, r);
    try std.testing.expectEqualSlices(usize, &.{ 3, 7 }, removed.items);
    try std.testing.expectEqual(@as(u16, 24), headerBitOffset(24, removed.items));
    try std.testing.expectEqual(@as(u16, 33), headerBitOffset(25, removed.items));
    try std.testing.expectEqual(@as(u16, 66), headerBitOffset(50, removed.items));
}

test "real camera and encoder parameter sets parse" {
    var sps: [32]Sps = @splat(.{});
    var pps: [256]Pps = @splat(.{});
    var buf: [64]u8 = undefined;
    var removed: std.ArrayListUnmanaged(usize) = .empty;
    defer removed.deinit(std.testing.allocator);
    const base = [_]u8{ 0x67, 0x42, 0xc0, 0x15, 0xda, 0x05, 0x07, 0xec, 0x05, 0xa8, 0x30, 0x30, 0x35, 0x28, 0x00, 0x00, 0x03, 0x00, 0x08, 0x00, 0x00, 0x03, 0x01, 0xe4, 0x78, 0xb1, 0x75 };
    _ = try parseSps(try unescape(&buf, &base, &removed, std.testing.allocator), &sps);
    try std.testing.expectEqual(@as(u8, 66), sps[0].profile_idc);
    try std.testing.expect(sps[0].constraint_set1);
    try std.testing.expectEqual(@as(u32, 320), sps[0].width());
    try std.testing.expectEqual(@as(u32, 240), sps[0].height());
    try std.testing.expectEqual(@as(u32, 2), sps[0].poc_type);
    _ = try parsePps(&.{ 0x68, 0xce, 0x3c, 0x80 }, &pps);
    try std.testing.expect(pps[0].valid and !pps[0].entropy_coding_mode);
    const high = [_]u8{ 0x67, 0x64, 0x00, 0x1e, 0xac, 0xd9, 0x42, 0x8d, 0xf9, 0x30, 0x16, 0xa0, 0xc0, 0xc0, 0xd4, 0xa0, 0x00, 0x00, 0x03, 0x00, 0x20, 0x00, 0x00, 0x03, 0x02, 0x91, 0xe2, 0xc5, 0xb2, 0xc0 };
    _ = try parseSps(try unescape(&buf, &high, &removed, std.testing.allocator), &sps);
    try std.testing.expectEqual(@as(u8, 100), sps[0].profile_idc);
    try std.testing.expectEqual(@as(u32, 160), sps[0].width());
    try std.testing.expectEqual(@as(u32, 90), sps[0].height());
    try std.testing.expectEqual(@as(u32, 4), sps[0].max_num_ref_frames);
    _ = try parsePps(&.{ 0x68, 0xeb, 0xec, 0x4c, 0x84, 0xc0 }, &pps);
    try std.testing.expect(pps[0].entropy_coding_mode and pps[0].transform_8x8_mode);
}

test "start codes split an access unit into NAL units" {
    const au = [_]u8{ 0, 0, 0, 1, 0x67, 1, 2, 0, 0, 1, 0x68, 3, 0, 0, 0, 1, 0x65, 4, 5 };
    var from: usize = 0;
    try std.testing.expectEqualSlices(u8, &.{ 0x67, 1, 2 }, nextNal(&au, &from).?);
    try std.testing.expectEqualSlices(u8, &.{ 0x68, 3 }, nextNal(&au, &from).?);
    try std.testing.expectEqualSlices(u8, &.{ 0x65, 4, 5 }, nextNal(&au, &from).?);
    try std.testing.expect(nextNal(&au, &from) == null);
}

test "the sliding window drops the oldest short-term frame" {
    var dpb = Dpb{};
    var h = SliceHeader{ .nal_ref_idc = 1, .idr = true };
    var f0 = Frame{ .surface = 1, .frame_num = 0 };
    _ = dpb.mark(&h, &f0, 2);
    h.idr = false;
    for (1..4) |i| {
        h.frame_num = @intCast(i);
        dpb.wrap(h.frame_num, 16);
        var f = Frame{ .surface = @intCast(i + 1), .frame_num = @intCast(i), .frame_num_wrap = @intCast(i) };
        _ = dpb.mark(&h, &f, 2);
    }
    try std.testing.expectEqual(@as(usize, 2), dpb.count);
    try std.testing.expect(!dpb.holds(1));
    try std.testing.expect(!dpb.holds(2));
    try std.testing.expect(dpb.holds(3) and dpb.holds(4));
}

test "P lists start from the most recent frame and honour modifications" {
    var dpb = Dpb{};
    dpb.frames[0] = .{ .surface = 10, .frame_num = 1, .frame_num_wrap = 1, .short_term = true };
    dpb.frames[1] = .{ .surface = 11, .frame_num = 2, .frame_num_wrap = 2, .short_term = true };
    dpb.frames[2] = .{ .surface = 12, .frame_num = 3, .frame_num_wrap = 3, .short_term = true };
    dpb.count = 3;
    const h = SliceHeader{ .slice_type = 0, .frame_num = 4 };
    var l0: [34]Frame = @splat(.{});
    var l1: [34]Frame = @splat(.{});
    const lens = initLists(&dpb, &h, 8, &l0, &l1);
    try std.testing.expectEqual(@as(usize, 3), lens[0]);
    try std.testing.expectEqual(@as(Id, 12), l0[0].surface);
    try std.testing.expectEqual(@as(Id, 10), l0[2].surface);
    try modifyList(&dpb, &l0, lens[0], 2, &.{.{ .idc = 0, .value = 2 }}, 4, 16);
    try std.testing.expectEqual(@as(Id, 10), l0[0].surface);
    try std.testing.expectEqual(@as(Id, 12), l0[1].surface);
}

test "picture order count type 0 wraps the LSB" {
    var sps = Sps{ .poc_type = 0, .log2_max_poc_lsb = 4 };
    var poc = Poc{};
    var h = SliceHeader{ .idr = true, .nal_ref_idc = 1, .poc_lsb = 0 };
    try std.testing.expectEqual(@as(i32, 0), poc.compute(&sps, &h)[0]);
    h.idr = false;
    h.poc_lsb = 14;
    try std.testing.expectEqual(@as(i32, -2), poc.compute(&sps, &h)[0]);
    h.poc_lsb = 2;
    try std.testing.expectEqual(@as(i32, 2), poc.compute(&sps, &h)[0]);
    sps.poc_type = 2;
    poc = .{};
    h = .{ .idr = false, .nal_ref_idc = 1, .frame_num = 3 };
    try std.testing.expectEqual(@as(i32, 6), poc.compute(&sps, &h)[0]);
}

test "NV12 surfaces copy out as cropped I420" {
    const src = [_]u8{ 1, 2, 3, 4, 5, 6, 7, 8, 20, 30, 21, 31 };
    var y: [4]u8 = undefined;
    var u: [1]u8 = undefined;
    var v: [1]u8 = undefined;
    fromNv12(&src, 4, 4, 8, 2, 0, 2, 2, &y, 2, &u, 1, &v, 1);
    try std.testing.expectEqualSlices(u8, &.{ 3, 4, 7, 8 }, &y);
    try std.testing.expectEqual(@as(u8, 21), u[0]);
    try std.testing.expectEqual(@as(u8, 31), v[0]);
}
