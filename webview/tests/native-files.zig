const std = @import("std");

extern fn g_free(?*anyopaque) void;
extern fn g_dir_make_tmp([*:0]const u8, ?*anyopaque) ?[*:0]u8;
extern fn fotone_files_grant(usize, [*:0]const u8, bool, bool) usize;
extern fn fotone_files_revoke(usize) void;
extern fn fotone_files_valid_name([*]const u8, usize) bool;
extern fn fotone_files_handle_request(usize, [*:0]const u8) [*:0]u8;

const grant = fotone_files_grant;
const revoke = fotone_files_revoke;

fn validName(name: []const u8) bool {
    return fotone_files_valid_name(name.ptr, name.len);
}

fn field(value: std.json.Value, key: []const u8) ?std.json.Value {
    return if (value == .object) value.object.get(key) else null;
}

fn respond(owner: usize, request: []const u8) !std.json.Parsed(std.json.Value) {
    const input = try std.testing.allocator.dupeZ(u8, request);
    defer std.testing.allocator.free(input);
    const reply = fotone_files_handle_request(owner, input);
    defer g_free(reply);
    return std.json.parseFromSlice(std.json.Value, std.testing.allocator, std.mem.span(reply), .{});
}

test "names that escape a directory are refused" {
    try std.testing.expect(validName("notes.txt"));
    try std.testing.expect(!validName(""));
    try std.testing.expect(!validName(".."));
    try std.testing.expect(!validName("a/b"));
    try std.testing.expect(!validName("a\\b"));
}

test "a granted directory can be listed, written, read, resolved and cleaned" {
    const root = g_dir_make_tmp("fotone-files-XXXXXX", null) orelse return error.TempDirectoryFailed;
    defer g_free(root);
    defer _ = std.c.rmdir(root);
    const owner: usize = 0x1000;
    defer revoke(owner);
    var buf: [256]u8 = undefined;
    const ro = grant(owner, root, true, false);
    {
        const r = try respond(owner, try std.fmt.bufPrint(&buf, "{{\"op\":\"child\",\"id\":{d},\"name\":\"a.txt\",\"kind\":\"file\",\"create\":true}}", .{ro}));
        defer r.deinit();
        try std.testing.expectEqualStrings("NotAllowedError", field(r.value, "error").?.string);
    }
    const id = grant(owner, root, true, true);
    try std.testing.expectEqual(ro, id);
    const sub = try std.fmt.bufPrint(&buf, "{{\"op\":\"child\",\"id\":{d},\"name\":\"docs\",\"kind\":\"directory\",\"create\":true}}", .{id});
    const d = try respond(owner, sub);
    defer d.deinit();
    const dir_id: usize = @intCast(field(d.value, "id").?.integer);
    const mk = try std.fmt.bufPrint(&buf, "{{\"op\":\"child\",\"id\":{d},\"name\":\"a.txt\",\"kind\":\"file\",\"create\":true}}", .{dir_id});
    const f = try respond(owner, mk);
    defer f.deinit();
    const file_id: usize = @intCast(field(f.value, "id").?.integer);
    const wr = try std.fmt.bufPrint(&buf, "{{\"op\":\"write\",\"id\":{d},\"data\":\"aGVsbG8=\"}}", .{file_id});
    const w = try respond(owner, wr);
    defer w.deinit();
    try std.testing.expect(field(w.value, "error") == null);
    const rd = try std.fmt.bufPrint(&buf, "{{\"op\":\"read\",\"id\":{d}}}", .{file_id});
    const r = try respond(owner, rd);
    defer r.deinit();
    try std.testing.expectEqualStrings("aGVsbG8=", field(r.value, "data").?.string);
    try std.testing.expectEqualStrings("text/plain", field(r.value, "type").?.string);
    const ls = try std.fmt.bufPrint(&buf, "{{\"op\":\"list\",\"id\":{d}}}", .{id});
    const l = try respond(owner, ls);
    defer l.deinit();
    const entries = field(l.value, "entries").?.array.items;
    try std.testing.expectEqual(@as(usize, 1), entries.len);
    try std.testing.expectEqualStrings("directory", field(entries[0], "kind").?.string);
    try std.testing.expectEqual(dir_id, @as(usize, @intCast(field(entries[0], "id").?.integer)));
    const rs = try std.fmt.bufPrint(&buf, "{{\"op\":\"resolve\",\"id\":{d},\"target\":{d}}}", .{ id, file_id });
    const p = try respond(owner, rs);
    defer p.deinit();
    const parts = field(p.value, "path").?.array.items;
    try std.testing.expectEqual(@as(usize, 2), parts.len);
    try std.testing.expectEqualStrings("a.txt", parts[1].string);
    const bad = try std.fmt.bufPrint(&buf, "{{\"op\":\"child\",\"id\":{d},\"name\":\"..\",\"kind\":\"file\"}}", .{id});
    const b = try respond(owner, bad);
    defer b.deinit();
    try std.testing.expectEqualStrings("TypeError", field(b.value, "error").?.string);
    const other = try std.fmt.bufPrint(&buf, "{{\"op\":\"read\",\"id\":{d}}}", .{file_id});
    const x = try respond(owner + 1, other);
    defer x.deinit();
    try std.testing.expectEqualStrings("NotFoundError", field(x.value, "error").?.string);
    const keep = try std.fmt.bufPrint(&buf, "{{\"op\":\"remove\",\"id\":{d},\"name\":\"docs\"}}", .{id});
    const k = try respond(owner, keep);
    defer k.deinit();
    try std.testing.expectEqualStrings("InvalidModificationError", field(k.value, "error").?.string);
    const rm = try std.fmt.bufPrint(&buf, "{{\"op\":\"remove\",\"id\":{d},\"name\":\"docs\",\"recursive\":true}}", .{id});
    const e = try respond(owner, rm);
    defer e.deinit();
    try std.testing.expect(field(e.value, "error") == null);
    revoke(owner);
    const after = try respond(owner, try std.fmt.bufPrint(&buf, "{{\"op\":\"list\",\"id\":{d}}}", .{id}));
    defer after.deinit();
    try std.testing.expectEqualStrings("NotFoundError", field(after.value, "error").?.string);
}
