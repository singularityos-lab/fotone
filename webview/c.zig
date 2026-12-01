pub const c = @cImport({
    @cUndef("_FORTIFY_SOURCE");
    @cInclude("webview.h");
    @cInclude("a11y.h");
    @cInclude("accent.h");
    @cInclude("passwords.h");
    @cInclude("permissions.h");
    @cInclude("services.h");
    @cInclude("settings.h");
    @cInclude("translate.h");
});
