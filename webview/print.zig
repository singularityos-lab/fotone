const std = @import("std");
const c = @import("c.zig").c;

pub const Done = *const fn (c.gpointer, c.gboolean) callconv(.c) void;

extern fn fotone_print_pages(c_int, c_int, f64, f64) c_int;
extern fn fotone_print_start(*c.GtkWidget, *c.WebKitWebView, ?*c.GtkWindow, ?*c.GtkPrintSettings, ?*c.GtkPageSetup, bool, ?Done, c.gpointer) void;
extern fn fotone_print_snapshot_completed([*c]c.GObject, ?*c.GAsyncResult, c.gpointer) void;
extern fn fotone_print_job_begin(?*c.GtkPrintOperation, ?*c.GtkPrintContext, c.gpointer) void;
extern fn fotone_print_job_draw(?*c.GtkPrintOperation, ?*c.GtkPrintContext, c_int, c.gpointer) void;
extern fn fotone_print_job_done(?*c.GtkPrintOperation, c.GtkPrintOperationResult, c.gpointer) void;

comptime {
    std.debug.assert(c.CAIRO_FORMAT_ARGB32 == 0);
    std.debug.assert(c.GTK_PRINT_OPERATION_ACTION_PRINT_DIALOG == 0);
    std.debug.assert(c.GTK_PRINT_OPERATION_ACTION_PRINT == 1);
    std.debug.assert(c.GTK_PRINT_OPERATION_RESULT_APPLY == 1);
    std.debug.assert(c.GTK_PRINT_OPERATION_RESULT_IN_PROGRESS == 3);
    @export(&takeSnapshot, .{ .name = "fotone_print_take_snapshot", .visibility = .hidden });
    @export(&connectSignals, .{ .name = "fotone_print_connect_signals", .visibility = .hidden });
    @export(&notifyDone, .{ .name = "fotone_print_notify_done", .visibility = .hidden });
}

fn takeSnapshot(web: *c.WebKitWebView, job: c.gpointer) callconv(.c) void {
    c.webkit_web_view_get_snapshot(web, c.WEBKIT_SNAPSHOT_REGION_FULL_DOCUMENT, c.WEBKIT_SNAPSHOT_OPTIONS_NONE, null, fotone_print_snapshot_completed, job);
}

fn connectSignals(op: *c.GtkPrintOperation, job: c.gpointer) callconv(.c) void {
    _ = c.g_signal_connect_data(op, "begin-print", @ptrCast(&fotone_print_job_begin), job, null, 0);
    _ = c.g_signal_connect_data(op, "draw-page", @ptrCast(&fotone_print_job_draw), job, null, 0);
    _ = c.g_signal_connect_data(op, "done", @ptrCast(&fotone_print_job_done), job, null, 0);
}

fn notifyDone(done: Done, data: c.gpointer, ok: c.gboolean) callconv(.c) void {
    done(data, ok);
}

pub const pages = fotone_print_pages;
pub const run = fotone_print_start;

test "documents are split across pages at the printed width" {
    try std.testing.expectEqual(@as(c_int, 1), pages(800, 600, 500, 700));
    try std.testing.expectEqual(@as(c_int, 3), pages(800, 3000, 500, 700));
    try std.testing.expectEqual(@as(c_int, 1), pages(0, 0, 500, 700));
}
