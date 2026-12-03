const std = @import("std");
const c = @import("../c.zig").c;

extern fn fotone_webapp_slug([*]u8, usize, [*]const u8, usize) usize;
extern fn fotone_webapp_id([*:0]const u8) ?[*:0]u8;
extern fn fotone_webapp_desktop_entry([*:0]const u8, [*:0]const u8, [*:0]const u8) [*:0]u8;

test "hosts become stable application ids" {
    var buf: [64]u8 = undefined;
    try std.testing.expectEqualStrings("app_example_org", buf[0..fotone_webapp_slug(&buf, buf.len, "App.Example.org", "App.Example.org".len)]);
    const id = fotone_webapp_id("https://mail.example.org/inbox").?;
    defer c.g_free(id);
    try std.testing.expectEqualStrings("dev.sinty.webapp.mail_example_org", std.mem.span(id));
}

test "desktop entries launch the viewer in app mode" {
    const e = fotone_webapp_desktop_entry("dev.sinty.webapp.x", "X", "https://x.org/");
    defer c.g_free(e);
    try std.testing.expect(std.mem.indexOf(u8, std.mem.span(e), "Exec=fotone-viewer --app dev.sinty.webapp.x https://x.org/\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, std.mem.span(e), "StartupWMClass=dev.sinty.webapp.x\n") != null);
}
