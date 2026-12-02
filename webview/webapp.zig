const std = @import("std");
const c = @import("c.zig").c;

extern fn fotone_webapp_slug([*]u8, usize, [*]const u8, usize) usize;
extern fn fotone_webapp_id([*:0]const u8) ?[*:0]u8;
extern fn fotone_webapp_desktop_entry([*:0]const u8, [*:0]const u8, [*:0]const u8) [*:0]u8;

extern fn fotone_webapp_install([*:0]const u8, [*:0]const u8, [*:0]const u8, ?*c.GdkTexture, [*c][*c]c.GError) ?[*:0]u8;
extern fn fotone_webapp_session([*:0]const u8) ?*c.WebKitNetworkSession;
extern fn fotone_webapp_page_icon(*c.WebKitWebView) ?*c.GdkTexture;

pub fn slug(out: []u8, host: []const u8) []const u8 {
    return out[0..fotone_webapp_slug(out.ptr, out.len, host.ptr, host.len)];
}

pub const appId = fotone_webapp_id;
pub const desktopEntry = fotone_webapp_desktop_entry;
pub const install = fotone_webapp_install;
pub const session = fotone_webapp_session;
pub const pageIcon = fotone_webapp_page_icon;

test "hosts become stable application ids" {
    var buf: [64]u8 = undefined;
    try std.testing.expectEqualStrings("app_example_org", slug(&buf, "App.Example.org"));
    const id = appId("https://mail.example.org/inbox").?;
    defer c.g_free(id);
    try std.testing.expectEqualStrings("dev.sinty.webapp.mail_example_org", std.mem.span(id));
}

test "desktop entries launch the viewer in app mode" {
    const e = desktopEntry("dev.sinty.webapp.x", "X", "https://x.org/");
    defer c.g_free(e);
    try std.testing.expect(std.mem.indexOf(u8, std.mem.span(e), "Exec=fotone-viewer --app dev.sinty.webapp.x https://x.org/\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, std.mem.span(e), "StartupWMClass=dev.sinty.webapp.x\n") != null);
}
