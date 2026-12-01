pub const c = @cImport({
    @cUndef("_FORTIFY_SOURCE");
    @cInclude("webview.h");
    @cInclude("a11y.h");
    @cInclude("accent.h");
    @cInclude("permissions.h");
    @cInclude("settings.h");
});
