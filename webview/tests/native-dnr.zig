const std = @import("std");
const c = @import("../c.zig").c;

const String = extern struct {
    data: [*]const u8,
    length: usize,
    owned: u8 = 0,
};

pub const Result = struct {
    json: []const u8,
    converted: usize,
    skipped: usize,
    buffer: *c.GString,

    pub fn deinit(r: Result) void {
        _ = c.g_string_free(r.buffer, 1);
    }
};

extern fn fotone_rule_convert(*const String, *usize, *usize) ?*c.GString;
extern fn fotone_rule_pattern(*c.GString, [*]const u8, usize) bool;

pub fn convert(dnr: []const u8) !Result {
    if (!std.unicode.utf8ValidateSlice(dnr)) return error.InvalidData;
    var converted: usize = 0;
    var skipped: usize = 0;
    const buffer = fotone_rule_convert(
        &.{ .data = dnr.ptr, .length = dnr.len },
        &converted,
        &skipped,
    ) orelse return error.InvalidData;
    return .{
        .json = buffer.str[0..buffer.len],
        .converted = converted,
        .skipped = skipped,
        .buffer = buffer,
    };
}

pub const Done = ?*const fn (c.gboolean, [*c]const c.GError, c.gpointer) callconv(.c) void;

extern fn fotone_rule_save(?*c.WebKitUserContentFilterStore, [*:0]const u8, [*]const u8, usize, Done, c.gpointer) void;
extern fn fotone_rule_remove(?*c.WebKitUserContentFilterStore, [*:0]const u8) void;
extern fn fotone_rule_install([*:0]const u8, [*:0]const u8, Done, c.gpointer) bool;

fn installInto(store: *c.WebKitUserContentFilterStore, id: [*:0]const u8, rules: []const u8, done: Done, data: c.gpointer) !Result {
    const result = try convert(rules);
    fotone_rule_save(store, id, result.json.ptr, result.json.len, done, data);
    return result;
}

test "url filters become content blocker patterns" {
    const out = c.g_string_new(null) orelse return error.OutOfMemory;
    defer _ = c.g_string_free(out, 1);
    for ([_][2][]const u8{
        .{ "||ads.example.com^", "^[a-z][a-z0-9+.-]*://([^/?#]*\\\\.)?ads\\\\.example\\\\.com([^a-zA-Z0-9_.%-].*)?$" },
        .{ "|https://x.org/*.js|", "^https://x\\\\.org/.*\\\\.js$" },
    }) |t| {
        _ = c.g_string_truncate(out, 0);
        try std.testing.expect(fotone_rule_pattern(out, t[0].ptr, t[0].len));
        try std.testing.expectEqualStrings(t[1], out.*.str[0..out.*.len]);
    }
}

test "priorities and allow rules keep the declarativeNetRequest order" {
    const r = try convert(
        \\[{"id":1,"priority":1,"action":{"type":"allow"},"condition":{"urlFilter":"good"}},
        \\ {"id":2,"priority":1,"action":{"type":"block"},"condition":{"urlFilter":"ads","resourceTypes":["script","image"]}},
        \\ {"id":3,"priority":2,"action":{"type":"block"},"condition":{"requestDomains":["a.org","b.org"]}},
        \\ {"id":4,"action":{"type":"redirect","redirect":{"url":"https://x.org/"}},"condition":{"urlFilter":"r"}},
        \\ {"id":5,"action":{"type":"modifyHeaders","responseHeaders":[{"header":"x-a","operation":"remove"}]},"condition":{"urlFilter":"h"}},
        \\ {"id":6,"action":{"type":"block"},"condition":{"urlFilter":"a","regexFilter":"b"}},
        \\ {"id":7,"action":{"type":"allowAllRequests"},"condition":{"urlFilter":"||trusted.org","resourceTypes":["main_frame"]}}]
    );
    defer r.deinit();
    try std.testing.expectEqual(@as(usize, 7), r.converted);
    try std.testing.expectEqual(@as(usize, 1), r.skipped);
    const s = r.json;
    const ads = std.mem.indexOf(u8, s, "\"ads\"").?;
    const good = std.mem.indexOf(u8, s, "\"good\"").?;
    const a_org = std.mem.indexOf(u8, s, "a\\\\.org").?;
    try std.testing.expect(ads < good);
    try std.testing.expect(good < a_org);
    try std.testing.expect(std.mem.indexOf(u8, s, "\"resource-type\":[\"script\",\"image\"]") != null);
    try std.testing.expect(std.mem.indexOf(u8, s, "\"if-top-url\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, s, "\"modify-headers\",\"priority\":1") != null);
}

test "invalid UTF-8 does not enter the Foundation JSON parser" {
    try std.testing.expect(!fotone_rule_install("invalid-utf8", "[\"\xff\"]", null, null));
}

fn compiled(ok: c.gboolean, err: [*c]const c.GError, data: c.gpointer) callconv(.c) void {
    const flag: *[2]c.gboolean = @ptrCast(@alignCast(data));
    if (ok == 0 and err != null) std.debug.print("compile error: {s}\n", .{err.*.message});
    flag[0] = 1;
    flag[1] = ok;
}

test "the engine compiles what the converter writes" {
    const dir = c.g_dir_make_tmp("fotone-dnr-XXXXXX", null) orelse return error.SkipZigTest;
    defer c.g_free(dir);
    const store = c.webkit_user_content_filter_store_new(dir) orelse return error.SkipZigTest;
    defer c.g_object_unref(store);
    var flag = [2]c.gboolean{ 0, 0 };
    const r = try installInto(store, "test",
        \\[{"id":1,"priority":1,"action":{"type":"block"},"condition":{"urlFilter":"||ads.example^","resourceTypes":["script","xmlhttprequest"],"domainType":"thirdParty"}},
        \\ {"id":2,"priority":2,"action":{"type":"allow"},"condition":{"urlFilter":"|https://ok.example/","initiatorDomains":["ok.example"]}},
        \\ {"id":3,"action":{"type":"upgradeScheme"},"condition":{"requestDomains":["plain.example"]}},
        \\ {"id":4,"action":{"type":"redirect","redirect":{"transform":{"scheme":"https","queryTransform":{"removeParams":["utm_source"]}}}},"condition":{"urlFilter":"utm_source="}},
        \\ {"id":5,"action":{"type":"modifyHeaders","requestHeaders":[{"header":"dnt","operation":"set","value":"1"}]},"condition":{"urlFilter":"*"}},
        \\ {"id":6,"action":{"type":"allowAllRequests"},"condition":{"urlFilter":"||trusted.example^","resourceTypes":["main_frame"]}}]
    , compiled, &flag);
    defer r.deinit();
    const ctx = c.g_main_context_default();
    var spins: usize = 0;
    while (flag[0] == 0 and spins < 2000) : (spins += 1) _ = c.g_main_context_iteration(ctx, 1);
    try std.testing.expect(flag[0] != 0);
    try std.testing.expect(flag[1] != 0);
    fotone_rule_remove(store, "test");
}
