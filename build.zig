const std = @import("std");

const net_archives = [_][]const u8{ "libngtcp2_crypto_gnutls.a", "libngtcp2.a", "libnghttp3.a" };

const pin = @embedFile("upstream/wpewebkit");
const dawn_pin = @embedFile("upstream/dawn");
const ngtcp2_pin = @embedFile("upstream/ngtcp2");
const nghttp3_pin = @embedFile("upstream/nghttp3");
const libwebrtc_pin = @embedFile("upstream/libwebrtc");
const libevent_pin = @embedFile("upstream/libevent");
const opus_pin = @embedFile("upstream/opus");

const engine_flags = [_][]const u8{
    "-DPORT=WPE",
    "-DCMAKE_BUILD_TYPE=Release",
    "-DCMAKE_C_COMPILER=clang",
    "-DCMAKE_CXX_COMPILER=clang++",
    "-DENABLE_WPE_PLATFORM=ON",
    "-DENABLE_WPE_LEGACY_API=OFF",
    "-DENABLE_WPE_QT_API=OFF",
    "-DENABLE_DOCUMENTATION=OFF",
    "-DENABLE_INTROSPECTION=OFF",
    "-DENABLE_BUBBLEWRAP_SANDBOX=OFF",
    "-DENABLE_SPEECH_SYNTHESIS=OFF",
    "-DENABLE_MINIBROWSER=OFF",
    "-DENABLE_API_TESTS=OFF",
    "-DENABLE_GAMEPAD=OFF",
    "-DENABLE_WEBDRIVER=ON",
    "-DENABLE_WEBDRIVER_BIDI=ON",
    "-DENABLE_JOURNALD_LOG=OFF",
    "-DUSE_LIBBACKTRACE=OFF",
    "-DUSE_SYSPROF_CAPTURE=OFF",
    "-DENABLE_WEB_RTC=ON",
    "-DUSE_GSTREAMER_WEBRTC=OFF",
    "-DUSE_LIBRICE=OFF",
    "-DENABLE_ENCRYPTED_MEDIA=ON",
    "-DENABLE_THUNDER=ON",
    "-DENABLE_WEB_AUTHN=ON",
    "-DENABLE_WEBGPU=ON",
    "-DCMAKE_SHARED_LINKER_FLAGS=-Wl,-Bsymbolic-functions",
};

const dawn_flags = [_][]const u8{
    "-DCMAKE_BUILD_TYPE=Release",
    "-DCMAKE_C_COMPILER=clang",
    "-DCMAKE_CXX_COMPILER=clang++",
    "-DDAWN_BUILD_MONOLITHIC_LIBRARY=SHARED",
    "-DDAWN_ENABLE_INSTALL=ON",
    "-DDAWN_ENABLE_VULKAN=ON",
    "-DDAWN_ENABLE_NULL=ON",
    "-DDAWN_ENABLE_DESKTOP_GL=OFF",
    "-DDAWN_ENABLE_OPENGLES=OFF",
    "-DDAWN_USE_X11=OFF",
    "-DDAWN_USE_WAYLAND=OFF",
    "-DDAWN_USE_GLFW=OFF",
    "-DDAWN_BUILD_SAMPLES=OFF",
    "-DDAWN_BUILD_TESTS=OFF",
    "-DDAWN_BUILD_BENCHMARKS=OFF",
    "-DDAWN_BUILD_PROTOBUF=OFF",
    "-DDAWN_FETCH_DEPENDENCIES=OFF",
    "-DTINT_BUILD_TESTS=OFF",
    "-DTINT_BUILD_CMD_TOOLS=OFF",
    "-DTINT_BUILD_SPV_READER=OFF",
    "-DTINT_BUILD_GLSL_WRITER=OFF",
    "-DTINT_BUILD_GLSL_VALIDATOR=OFF",
    "-DTINT_BUILD_HLSL_WRITER=OFF",
    "-DTINT_BUILD_IR_BINARY=OFF",
    "-DCMAKE_SHARED_LINKER_FLAGS=-Wl,-Bsymbolic",
};

fn pinValue(comptime key: []const u8) []const u8 {
    return pinOf(pin, key);
}

fn pinOf(comptime text: []const u8, comptime key: []const u8) []const u8 {
    @setEvalBranchQuota(100000);
    var it = std.mem.tokenizeScalar(u8, text, '\n');
    while (it.next()) |line| {
        if (std.mem.startsWith(u8, line, key ++ " ")) return line[key.len + 1 ..];
    }
    @compileError("upstream/wpewebkit has no " ++ key);
}

fn platformModule(b: *std.Build, root: []const u8, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, src: []const u8, out: []const u8, ocdm: *std.Build.Step.Compile) *std.Build.Module {
    const mod = b.createModule(.{
        .root_source_file = b.path(root),
        .target = target,
        .optimize = optimize,
        .pic = true,
        .link_libc = true,
    });
    _ = src;
    mod.addIncludePath(.{ .cwd_relative = b.pathJoin(&.{ out, "stage", "usr", "local", "include", "wpe-webkit-2.0", "wpe-platform" }) });
    mod.addIncludePath(b.path("platform"));
    mod.addLibraryPath(.{ .cwd_relative = b.pathJoin(&.{ out, "stage", "usr", "local", "lib" }) });
    mod.addRPath(.{ .cwd_relative = b.pathJoin(&.{ out, "stage", "usr", "local", "lib" }) });
    mod.linkSystemLibrary("WPEWebKit-2.0", .{ .use_pkg_config = .no });
    mod.linkLibrary(ocdm);
    for ([_][]const u8{ "glib-2.0", "gobject-2.0", "gio-2.0", "epoxy", "gbm", "libdrm" }) |s| mod.linkSystemLibrary(s, .{});
    return mod;
}

fn webviewModule(b: *std.Build, root: []const u8, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, src: []const u8, out: []const u8, ocdm: *std.Build.Step.Compile) *std.Build.Module {
    const mod = platformModule(b, root, target, optimize, src, out, ocdm);
    mod.addIncludePath(.{ .cwd_relative = b.pathJoin(&.{ out, "stage", "usr", "local", "include", "wpe-webkit-2.0" }) });
    mod.addIncludePath(b.path("webview"));
    mod.linkSystemLibrary("gtk4", .{});
    mod.linkSystemLibrary("libsoup-3.0", .{});
    mod.linkSystemLibrary("libsecret-1", .{});
    return mod;
}

fn flavor(b: *std.Build, gtk3: bool) *std.Build.Step.Options {
    const o = b.addOptions();
    o.addOption(bool, "gtk3", gtk3);
    return o;
}

fn proxy3Module(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, out: []const u8, engine_mod: *std.Build.Module, platform: *std.Build.Step.Compile) *std.Build.Module {
    const lib = b.pathJoin(&.{ out, "stage", "usr", "local", "lib" });
    const mod = b.createModule(.{ .root_source_file = b.path("proxy/proxy.zig"), .target = target, .optimize = optimize, .pic = true, .link_libc = true });
    mod.addIncludePath(.{ .cwd_relative = b.pathJoin(&.{ out, "stage", "usr", "local", "include", "wpe-webkit-2.0" }) });
    mod.addIncludePath(.{ .cwd_relative = b.pathJoin(&.{ out, "stage", "usr", "local", "include", "wpe-webkit-2.0", "wpe-platform" }) });
    mod.addIncludePath(b.path("platform"));
    mod.addIncludePath(b.path("proxy"));
    mod.addLibraryPath(.{ .cwd_relative = lib });
    mod.addRPath(.{ .cwd_relative = lib });
    mod.addImport("engine", engine_mod);
    mod.addOptions("options", flavor(b, true));
    mod.linkLibrary(platform);
    mod.linkSystemLibrary("WPEWebKit-2.0", .{ .use_pkg_config = .no, .needed = true });
    for ([_][]const u8{ "glib-2.0", "gobject-2.0", "gio-2.0", "gtk+-3.0", "cairo-gobject", "libsoup-3.0", "epoxy" }) |s| mod.linkSystemLibrary(s, .{});
    return mod;
}

fn placeFile(b: *std.Build, file: std.Build.LazyPath, dest: []const u8) *std.Build.Step {
    const copy = b.addSystemCommand(&.{ "sh", "-ec", "mkdir -p \"$(dirname \"$2\")\" && cp \"$1\" \"$2\"", "place" });
    copy.addFileArg(file);
    copy.addArg(dest);
    return &copy.step;
}

fn netModule(b: *std.Build, target: std.Build.ResolvedTarget, quic: []const u8, archives: ?[]const u8) *std.Build.Module {
    const m = b.createModule(.{ .root_source_file = b.path("net/pool.zig"), .target = target, .optimize = .ReleaseFast, .pic = true, .link_libc = true });
    m.addIncludePath(b.path("net"));
    m.addIncludePath(.{ .cwd_relative = b.pathJoin(&.{ quic, "include" }) });
    m.linkSystemLibrary("glib-2.0", .{});
    m.linkSystemLibrary("gio-2.0", .{});
    m.linkSystemLibrary("gnutls", .{});
    if (archives) |dir| for (net_archives) |a| m.addObjectFile(.{ .cwd_relative = b.pathJoin(&.{ dir, a }) });
    return m;
}

const Cross = struct {
    arch: []const u8,
    triple: []const u8,
    sysroot: ?[]const u8,
    toolchain: ?[]const u8,
    foundation_clang: []const u8,

    fn cmake(c: Cross, b: *std.Build, run: *std.Build.Step.Run) void {
        const root = c.sysroot orelse return;
        run.addArgs(&.{
            "-DCMAKE_SYSTEM_NAME=Linux",
            b.fmt("-DCMAKE_SYSTEM_PROCESSOR={s}", .{c.arch}),
            b.fmt("-DCMAKE_SYSROOT={s}", .{root}),
            b.fmt("-DCMAKE_C_COMPILER_TARGET={s}", .{c.triple}),
            b.fmt("-DCMAKE_CXX_COMPILER_TARGET={s}", .{c.triple}),
            "-DCMAKE_FIND_ROOT_PATH_MODE_PROGRAM=NEVER",
            "-DCMAKE_FIND_ROOT_PATH_MODE_LIBRARY=ONLY",
            "-DCMAKE_FIND_ROOT_PATH_MODE_INCLUDE=ONLY",
            "-DCMAKE_FIND_ROOT_PATH_MODE_PACKAGE=ONLY",
        });
        if (c.toolchain) |t| run.addArgs(&.{
            b.fmt("-DCMAKE_C_COMPILER_EXTERNAL_TOOLCHAIN={s}", .{t}),
            b.fmt("-DCMAKE_CXX_COMPILER_EXTERNAL_TOOLCHAIN={s}", .{t}),
        });
        c.pkgConfig(b, run);
    }

    fn autotools(c: Cross, b: *std.Build, run: *std.Build.Step.Run, clang: []const u8) void {
        const root = c.sysroot orelse return;
        const gcc = if (c.toolchain) |t| b.fmt(" --gcc-toolchain={s}", .{t}) else "";
        run.setEnvironmentVariable("HOST", c.triple);
        run.setEnvironmentVariable("CC", b.fmt("{s} --target={s} --sysroot={s}{s}", .{ clang, c.triple, root, gcc }));
        run.setEnvironmentVariable("CXX", b.fmt("clang++ --target={s} --sysroot={s}{s}", .{ c.triple, root, gcc }));
        c.pkgConfig(b, run);
    }

    fn pkgConfig(c: Cross, b: *std.Build, run: *std.Build.Step.Run) void {
        const root = c.sysroot orelse return;
        run.setEnvironmentVariable("PKG_CONFIG_SYSROOT_DIR", root);
        run.setEnvironmentVariable("PKG_CONFIG_LIBDIR", b.fmt("{s}/usr/lib/pkgconfig:{s}/usr/share/pkgconfig", .{ root, root }));
    }
};

fn perfCommand(b: *std.Build, foundation: []const u8, output: []const u8, mode: []const u8) struct { *std.Build.Step.Run, std.Build.LazyPath } {
    const run = b.addSystemCommand(&.{ b.pathFromRoot("fotone-perf/build.sh"), foundation });
    run.addDirectoryArg(b.path("fotone-perf"));
    for ([_][]const u8{
        "build.sh", "js.html", "scroll.html", "dom.html",
        "foundation.package", "foundation.lock",
        "native/glib.c",
        "src/baseline.fn", "src/bundle.fn",
        "src/decimal.fn", "src/io.fn",
        "src/main.fn", "src/measure.fn", "src/metrics.fn",
    }) |path| run.addFileInput(b.path(b.pathJoin(&.{ "fotone-perf", path })));
    const binary = run.addOutputFileArg(output);
    run.addArg(mode);
    return .{ run, binary };
}

fn foundationLibrary(
    b: *std.Build,
    compiler: []const u8,
    target: std.Build.ResolvedTarget,
    cross: Cross,
    project: []const u8,
    name: []const u8,
    sources: []const []const u8,
    hidden: bool,
) struct { *std.Build.Step.Run, std.Build.LazyPath } {
    const script = "tools/foundation-library.sh";
    const run = b.addSystemCommand(&.{ b.pathFromRoot(script), compiler });
    run.addFileInput(b.path(script));
    run.addDirectoryArg(b.path(project));
    for ([_][]const u8{ "foundation.package", "foundation.lock" }) |file|
        run.addFileInput(b.path(b.pathJoin(&.{ project, file })));
    for (sources) |file|
        run.addFileInput(b.path(b.pathJoin(&.{ project, file })));
    if (cross.sysroot != null) {
        cross.autotools(b, run, cross.foundation_clang);
    } else if (!target.query.isNative()) {
        const triple = target.query.zigTriple(b.allocator) catch @panic("out of memory");
        run.setEnvironmentVariable("CC", b.fmt("{s} cc -target {s}", .{ b.graph.zig_exe, triple }));
    }
    if (hidden) run.setEnvironmentVariable("FOTONE_NATIVE_CFLAGS", "-fvisibility=hidden");
    return .{ run, run.addOutputDirectoryArg(name) };
}

fn linkWebviewFoundation(b: *std.Build, mod: *std.Build.Module, archive: std.Build.LazyPath) void {
    mod.addCSourceFile(.{ .file = b.path("webview/a11y.c"), .flags = &.{"-fvisibility=hidden"} });
    mod.addCSourceFile(.{ .file = b.path("webview/accent.c"), .flags = &.{"-fvisibility=hidden"} });
    mod.addCSourceFile(.{ .file = b.path("webview/desktop.c"), .flags = &.{"-fvisibility=hidden"} });
    mod.addCSourceFile(.{ .file = b.path("webview/passwords.c"), .flags = &.{"-fvisibility=hidden"} });
    mod.addCSourceFile(.{ .file = b.path("webview/permissions.c"), .flags = &.{"-fvisibility=hidden"} });
    mod.addCSourceFile(.{ .file = b.path("webview/services.c"), .flags = &.{"-fvisibility=hidden"} });
    mod.addCSourceFile(.{ .file = b.path("webview/settings.c"), .flags = &.{"-fvisibility=hidden"} });
    mod.addCSourceFile(.{ .file = b.path("webview/translate.c"), .flags = &.{"-fvisibility=hidden"} });
    mod.addObjectFile(archive);
    mod.linkSystemLibrary("m", .{ .use_pkg_config = .no });
    mod.linkSystemLibrary("dl", .{ .use_pkg_config = .no });
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const version = comptime pinValue("version");
    const src = b.option([]const u8, "upstream-src", "unpacked WPE WebKit tree") orelse b.pathFromRoot(b.fmt("upstream/src/wpewebkit-{s}", .{version}));
    const out = b.option([]const u8, "upstream-build", "WPE WebKit build directory") orelse b.pathFromRoot("upstream/build");
    const jobs = b.option(u32, "jobs", "parallel engine compile jobs") orelse 2;
    const dawn_src = b.option([]const u8, "dawn-src", "Dawn checkout") orelse b.pathFromRoot("upstream/src/dawn");
    const dawn_out = b.option([]const u8, "dawn-build", "Dawn build directory") orelse b.pathFromRoot("upstream/dawn-build");
    const arch = @tagName(target.result.cpu.arch);
    const cross: Cross = .{
        .arch = arch,
        .triple = b.option([]const u8, "triple", "target triple of the cross engine build") orelse b.fmt("{s}-linux-gnu", .{arch}),
        .sysroot = b.option([]const u8, "sysroot", "target sysroot, turns the engine build into a cross build"),
        .toolchain = b.option([]const u8, "gcc-toolchain", "GCC toolchain prefix with the cross linker and runtime"),
        .foundation_clang = b.option([]const u8, "foundation-clang", "Clang executable for cross-compiled Foundation archives") orelse "clang",
    };

    const dawn_fetch = b.addSystemCommand(&.{ "sh", "-ec",
        \\[ -d "$1/.git" ] && exit 0
        \\git init -q "$1"
        \\git -C "$1" fetch -q --depth 1 "$2" "$3"
        \\git -C "$1" checkout -q FETCH_HEAD
        \\cd "$1" && python3 tools/fetch_dawn_dependencies.py -s
    , "dawn-fetch", dawn_src, comptime pinOf(dawn_pin, "url"), comptime pinOf(dawn_pin, "commit") });
    const dawn_configure = b.addSystemCommand(&.{ "cmake", "-G", "Ninja", "-S", dawn_src, "-B", dawn_out });
    dawn_configure.addArgs(&dawn_flags);
    cross.cmake(b, dawn_configure);
    dawn_configure.step.dependOn(&dawn_fetch.step);
    const dawn_compile = b.addSystemCommand(&.{ "ninja", "-C", dawn_out, b.fmt("-j{d}", .{jobs}) });
    dawn_compile.step.dependOn(&dawn_configure.step);
    const dawn_stage = b.addSystemCommand(&.{ "cmake", "--install", dawn_out });
    dawn_stage.setEnvironmentVariable("DESTDIR", b.pathJoin(&.{ out, "stage" }));
    dawn_stage.step.dependOn(&dawn_compile.step);
    b.step("dawn", "fetch and build Dawn for WebGPU").dependOn(&dawn_stage.step);

    const quic = b.pathJoin(&.{ out, "quic" });
    const quic_build = b.addSystemCommand(&.{ "sh", "-ec",
        \\[ -f "$1/lib/libngtcp2_crypto_gnutls.a" ] && exit 0
        \\mkdir -p "$1/src"
        \\build() {
        \\  t="$1/src/$2.tar.xz"
        \\  [ -f "$t" ] || curl -fsSL -o "$t" "$3"
        \\  echo "$4  $t" | sha256sum -c -
        \\  tar --no-same-owner -C "$1/src" -xf "$t"
        \\  cd "$1/src/$2"
        \\  shift 4
        \\  CFLAGS="-O2 -fPIC" ./configure ${HOST:+--host=$HOST} --prefix="$P" --enable-lib-only --disable-shared --enable-static --with-pic "$@"
        \\  make -j"$J" && make install
        \\}
        \\P="$1" J="$2"
        \\build "$1" "nghttp3-$3" "$4" "$5"
        \\build "$1" "ngtcp2-$6" "$7" "$8" --with-gnutls --without-openssl --without-libnghttp3
    , "quic", quic, b.fmt("{d}", .{jobs}), comptime pinOf(nghttp3_pin, "version"), comptime pinOf(nghttp3_pin, "url"), comptime pinOf(nghttp3_pin, "sha256"), comptime pinOf(ngtcp2_pin, "version"), comptime pinOf(ngtcp2_pin, "url"), comptime pinOf(ngtcp2_pin, "sha256") });
    cross.autotools(b, quic_build, "clang");
    const quic_lib = b.pathJoin(&.{ quic, "lib" });

    const rtc = b.pathJoin(&.{ out, "rtc" });
    const rtc_build = b.addSystemCommand(&.{ "sh", "-ec",
        \\[ -f "$1/lib/libopus.a" ] && exit 0
        \\mkdir -p "$1/src"
        \\build() {
        \\  t="$1/src/$2.tar.gz"
        \\  [ -f "$t" ] || curl -fsSL -o "$t" "$3"
        \\  echo "$4  $t" | sha256sum -c -
        \\  tar --no-same-owner -C "$1/src" -xzf "$t"
        \\  cd "$1/src/$2"
        \\  shift 4
        \\  CFLAGS="-O2 -fPIC" ./configure ${HOST:+--host=$HOST} --prefix="$P" --disable-shared --enable-static --with-pic "$@"
        \\  make -j"$J" && make install
        \\}
        \\P="$1" J="$2"
        \\build "$1" "libevent-$3" "$4" "$5" --disable-openssl --disable-samples --disable-libevent-regress
        \\build "$1" "opus-$6" "$7" "$8" --disable-doc --disable-extra-programs
    , "rtc", rtc, b.fmt("{d}", .{jobs}), comptime pinOf(libevent_pin, "version"), comptime pinOf(libevent_pin, "url"), comptime pinOf(libevent_pin, "sha256"), comptime pinOf(opus_pin, "version"), comptime pinOf(opus_pin, "url"), comptime pinOf(opus_pin, "sha256") });
    cross.autotools(b, rtc_build, "clang");
    const net_libs = b.fmt("{s}/{s};{s}/{s};{s}/{s};-lgnutls", .{ quic_lib, net_archives[0], quic_lib, net_archives[1], quic_lib, net_archives[2] });

    const lower = b.addRunArtifact(b.addExecutable(.{
        .name = "fotone-lower",
        .root_module = b.createModule(.{ .root_source_file = b.path("webgpu/lower.zig"), .target = b.resolveTargetQuery(.{ .abi = .musl }), .optimize = .Debug, .link_libc = true }),
    }));
    const lowered = lower.addOutputFileArg("webkit_webgpu.h");
    lower.addFileArg(.{ .cwd_relative = b.pathJoin(&.{ src, "Source", "WebGPU", "WebGPU", "WebGPU.h" }) });
    lower.addFileArg(.{ .cwd_relative = b.pathJoin(&.{ src, "Source", "WebGPU", "WebGPU", "WebGPUExt.h" }) });

    const webgpu_mod = b.createModule(.{ .root_source_file = b.path("webgpu/webgpu.zig"), .target = target, .optimize = .ReleaseFast, .pic = true, .link_libc = true });
    webgpu_mod.addIncludePath(lowered.dirname());
    webgpu_mod.addIncludePath(.{ .cwd_relative = b.pathJoin(&.{ dawn_out, "gen", "include" }) });

    const fetch = b.addSystemCommand(&.{ "sh", "-ec",
        \\[ -d "$1" ] && exit 0
        \\mkdir -p "$(dirname "$1")"
        \\t="$1.tar.xz"
        \\[ -f "$t" ] || curl -fsSL -o "$t" "$2"
        \\echo "$3  $t" | sha256sum -c -
        \\tar -C "$(dirname "$1")" -xf "$t"
        \\for p in $(awk '{print $2}' "$4"); do patch -d "$1" -p1 -N < "$(dirname "$4")/$p"; done
    , "fetch", src, comptime pinValue("url"), comptime pinValue("sha256"), b.pathFromRoot("patches/series") });
    lower.step.dependOn(&fetch.step);

    const upstream_step = b.step("upstream", "collect the patches meant for WebKit upstream");
    const collect = b.addSystemCommand(&.{ "sh", "-ec",
        \\mkdir -p "$1"
        \\awk '$1 == "upstream" {print $2}' "$2" | while read -r p; do cp "$(dirname "$2")/$p" "$1/"; echo "$p"; done
    , "upstream", b.getInstallPath(.prefix, "upstream-patches"), b.pathFromRoot("patches/series") });
    upstream_step.dependOn(&collect.step);

    const foundation = b.option([]const u8, "foundation", "Foundation self-hosted compiler") orelse "foundationc-selfhost";
    const native_hooks, const hooks_output = foundationLibrary(b, foundation, target, cross, "hooks", "foundation-hooks", &.{
        "native/memory.c", "src/dns.fn", "src/memory.fn", "src/proc.fn",
    }, false);
    const hooks_archive = hooks_output.path(b, "lib/libfotone_foundation_hooks.a");
    b.step("foundation-hooks", "build the Foundation WebKit hooks").dependOn(&native_hooks.step);

    const native_net, const net_output = foundationLibrary(b, foundation, target, cross, "net", "foundation-net", &.{
        "src/routes.fn",
    }, true);
    const net_archive = net_output.path(b, "lib/libfotone_net.a");
    b.step("foundation-net", "build the Foundation HTTP/3 route policy").dependOn(&native_net.step);

    const native_pool, const pool_output = foundationLibrary(b, foundation, target, cross, "net-pool", "foundation-pool", &.{
        "src/events.fn", "src/host.fn", "src/registry.fn", "src/route-table.fn", "src/routes.fn", "src/storage.fn", "src/tasks.fn", "src/worker.fn",
    }, true);
    const pool_archive = pool_output.path(b, "lib/libfotone_pool.a");
    b.step("foundation-pool", "build the Foundation HTTP/3 worker").dependOn(&native_pool.step);

    const native_streams, const streams_output = foundationLibrary(b, foundation, target, cross, "net-streams", "foundation-streams", &.{
        "src/batch.fn", "src/callbacks.fn", "src/connection.fn", "src/http3.fn", "src/lifecycle.fn", "src/packets.fn", "src/quic-events.fn", "src/quic.fn", "src/response.fn", "src/socket.fn", "src/submission.fn",
    }, true);
    const streams_archive = streams_output.path(b, "lib/libfotone_streams.a");
    b.step("foundation-streams", "build the Foundation HTTP/3 streams").dependOn(&native_streams.step);

    const hooks = b.addLibrary(.{
        .name = "fotone-hooks",
        .linkage = .static,
        .root_module = b.createModule(.{ .root_source_file = b.path("hooks/hooks.zig"), .target = target, .optimize = .ReleaseFast, .pic = true, .link_libc = true }),
    });
    hooks.root_module.addImport("webgpu", webgpu_mod);
    hooks.root_module.addCSourceFile(.{ .file = b.path("net/dns.c"), .flags = &.{"-fvisibility=hidden"} });
    hooks.root_module.linkSystemLibrary("gio-2.0", .{});
    const net_mod = netModule(b, target, quic, null);
    const net_test_mod = netModule(b, target, quic, quic_lib);
    net_test_mod.addObjectFile(net_archive);
    net_test_mod.addObjectFile(pool_archive);
    net_test_mod.addObjectFile(streams_archive);
    hooks.root_module.addImport("net", net_mod);
    hooks.step.dependOn(&dawn_compile.step);
    hooks.step.dependOn(&quic_build.step);

    const ocdm_mod = b.createModule(.{ .root_source_file = b.path("ocdm/ocdm.zig"), .target = target, .optimize = optimize, .pic = true, .link_libc = true });
    ocdm_mod.addIncludePath(b.path("ocdm"));
    ocdm_mod.linkSystemLibrary("gstreamer-1.0", .{});
    const ocdm = b.addLibrary(.{
        .name = "ocdm",
        .linkage = .dynamic,
        .version = .{ .major = 1, .minor = 0, .patch = 0 },
        .root_module = ocdm_mod,
        .use_llvm = true,
    });
    b.installArtifact(ocdm);

    const configure = b.addSystemCommand(&.{ "cmake", "-G", "Ninja", "-S", src, "-B", out });
    configure.addArgs(&engine_flags);
    cross.cmake(b, configure);
    if (b.option([]const []const u8, "engine-cmake", "extra CMake definition for the engine, repeatable")) |extra| configure.addArgs(extra);
    configure.addArg(b.fmt("-DTHUNDER_INCLUDE_DIR={s}", .{b.pathFromRoot("ocdm")}));
    const ocdm_lib = b.pathJoin(&.{ out, "lib", "libocdm.so.1" });
    configure.step.dependOn(placeFile(b, ocdm.getEmittedBin(), ocdm_lib));
    configure.addArg(b.fmt("-DTHUNDER_LIBRARY={s}", .{ocdm_lib}));
    if (cross.sysroot != null) configure.addArg(b.fmt("-DCMAKE_EXE_LINKER_FLAGS=-Wl,-rpath-link,{s}", .{b.pathJoin(&.{ out, "lib" })}));
    const hooks_lib = b.pathJoin(&.{ out, "libfotone-hooks.a" });
    configure.step.dependOn(placeFile(b, hooks.getEmittedBin(), hooks_lib));
    const native_hooks_lib = b.pathJoin(&.{ out, "libfotone-foundation-hooks.a" });
    configure.step.dependOn(placeFile(b, hooks_archive, native_hooks_lib));
    const native_net_lib = b.pathJoin(&.{ out, "libfotone-net.a" });
    configure.step.dependOn(placeFile(b, net_archive, native_net_lib));
    configure.addArg(b.fmt("-DFOTONE_HOOKS={s};{s}", .{ hooks_lib, native_hooks_lib }));
    const native_pool_lib = b.pathJoin(&.{ out, "libfotone-pool.a" });
    configure.step.dependOn(placeFile(b, pool_archive, native_pool_lib));
    const native_streams_lib = b.pathJoin(&.{ out, "libfotone-streams.a" });
    configure.step.dependOn(placeFile(b, streams_archive, native_streams_lib));
    configure.addArg(b.fmt("-DFOTONE_NET_LIBS={s};{s};{s};{s}", .{ native_pool_lib, native_streams_lib, native_net_lib, net_libs }));
    configure.step.dependOn(&fetch.step);
    configure.addArgs(&.{
        b.fmt("-DLIBEVENT_INCLUDE_DIR={s}/include", .{rtc}),
        b.fmt("-DLIBEVENT_LIBRARY={s}/lib/libevent.a", .{rtc}),
        b.fmt("-DLIBOPUS_INCLUDE_DIR={s}/include/opus", .{rtc}),
        b.fmt("-DLIBOPUS_LIBRARY={s}/lib/libopus.a", .{rtc}),
    });
    const webrtc_fetch = b.addSystemCommand(&.{ "sh", "-ec",
        \\[ -f "$1/$4/CMakeLists.txt" ] && exit 0
        \\c="$1.libwebrtc"
        \\rm -rf "$c"
        \\git init -q "$c"
        \\git -C "$c" sparse-checkout set --no-cone "/$4/"
        \\git -C "$c" fetch -q --filter=blob:none --depth 1 "$2" "$3"
        \\git -C "$c" checkout -q FETCH_HEAD
        \\cp -a "$c/$4" "$1/$4"
        \\rm -rf "$c"
        \\for p in "$5"/libwebrtc-*.patch; do patch -d "$1/$4" -p1 -N < "$p"; done
    , "webrtc-fetch", src, comptime pinOf(libwebrtc_pin, "url"), comptime pinOf(libwebrtc_pin, "commit"), comptime pinOf(libwebrtc_pin, "path"), b.pathFromRoot("patches") });
    webrtc_fetch.step.dependOn(&fetch.step);
    configure.step.dependOn(&webrtc_fetch.step);
    configure.step.dependOn(&rtc_build.step);

    const compile = b.addSystemCommand(&.{ "ninja", "-C", out, b.fmt("-j{d}", .{jobs}) });
    compile.step.dependOn(&configure.step);
    const stage = b.addSystemCommand(&.{ "cmake", "--install", out });
    stage.setEnvironmentVariable("DESTDIR", b.pathJoin(&.{ out, "stage" }));
    stage.step.dependOn(&compile.step);
    const stage_ocdm = b.addSystemCommand(&.{ "cp", "-P" });
    stage_ocdm.addFileArg(ocdm.getEmittedBin());
    stage_ocdm.addArg(b.pathJoin(&.{ out, "stage", "usr", "local", "lib" }));
    stage_ocdm.step.dependOn(&stage.step);
    b.step("engine", "fetch, patch and build WPE WebKit").dependOn(&stage_ocdm.step);

    const native_platform, const platform_output = foundationLibrary(b, foundation, target, cross, "platform", "foundation-platform", &.{ "src/display-drm.fn", "src/display-egl.fn", "src/display.fn", "src/screen.fn", "src/toplevel.fn", "src/view-accessible.fn", "src/view-cursor.fn", "src/view.fn" }, true);
    const platform_archive = platform_output.path(b, "lib/libfotone_platform.a");
    b.step("foundation-platform", "build the Foundation platform archive").dependOn(&native_platform.step);
    const platform = b.addLibrary(.{
        .name = "fotone",
        .linkage = .dynamic,
        .version = .{ .major = 0, .minor = 1, .patch = 0 },
        .root_module = platformModule(b, "platform/fotone.zig", target, optimize, src, out, ocdm),
        .use_llvm = true,
    });
    platform.root_module.addObjectFile(platform_archive);
    platform.installHeader(b.path("platform/fotone.h"), "fotone/fotone.h");
    b.installArtifact(platform);

    const native_webview, const webview_output = foundationLibrary(b, foundation, target, cross, "webview", "foundation-webview", &.{
        "src/a11y.fn", "src/accent.fn", "src/contacts.fn", "src/desktop.fn", "src/memory.fn",
        "src/passwords.fn",
        "src/permissions.fn", "src/proc.fn",
        "src/services.fn", "src/settings.fn", "src/translate.fn",
    }, true);
    const webview_archive = webview_output.path(b, "lib/libfotone_webview.a");
    b.step("foundation-webview", "build the Foundation webview archive").dependOn(&native_webview.step);

    const native_webapp, const webapp_output = foundationLibrary(b, foundation, target, cross, "webview-app", "foundation-webapp", &.{ "src/app.fn", "src/icon.fn", "src/install.fn" }, true);
    const webapp_archive = webapp_output.path(b, "lib/libfotone_webapp.a");
    b.step("foundation-webapp", "build the Foundation web app archive").dependOn(&native_webapp.step);

    const native_print, const print_output = foundationLibrary(b, foundation, target, cross, "webview-print", "foundation-print", &.{ "src/job.fn", "src/print.fn" }, true);
    const print_archive = print_output.path(b, "lib/libfotone_print.a");
    b.step("foundation-print", "build the Foundation print archive").dependOn(&native_print.step);

    const webview_mod = webviewModule(b, "webview/sitwebview.zig", target, optimize, src, out, ocdm);
    linkWebviewFoundation(b, webview_mod, webview_archive);
    webview_mod.addObjectFile(webapp_archive);
    webview_mod.addObjectFile(print_archive);
    webview_mod.linkLibrary(platform);
    const webview = b.addLibrary(.{
        .name = "sitwebview",
        .linkage = .dynamic,
        .version = .{ .major = 0, .minor = 1, .patch = 0 },
        .root_module = webview_mod,
        .use_llvm = true,
    });
    webview.installHeader(b.path("webview/sitwebview.h"), "sit/sitwebview.h");
    b.installArtifact(webview);
    b.installFile("webview/site-exceptions.json", "share/fotone/site-exceptions.json");

    const viewer_mod = webviewModule(b, "viewer/main.zig", target, optimize, src, out, ocdm);
    viewer_mod.addIncludePath(b.path("viewer"));
    viewer_mod.linkLibrary(webview);
    viewer_mod.linkLibrary(platform);
    const viewer = b.addExecutable(.{ .name = "fotone-viewer", .root_module = viewer_mod, .use_llvm = true });
    b.installArtifact(viewer);
    const run = b.addRunArtifact(viewer);
    if (b.args) |a| run.addArgs(a);
    b.step("run", "open a page in the viewer").dependOn(&run.step);

    const perf, const perf_output = perfCommand(b, foundation, "fotone-perf", "build");
    if (cross.sysroot != null) {
        cross.autotools(b, perf, cross.foundation_clang);
    } else if (!target.query.isNative()) {
        const triple = target.query.zigTriple(b.allocator) catch @panic("out of memory");
        perf.setEnvironmentVariable("CC", b.fmt("{s} cc -target {s}", .{ b.graph.zig_exe, triple }));
    }
    const install_perf = b.addInstallBinFile(perf_output, "fotone-perf");
    b.getInstallStep().dependOn(&install_perf.step);
    b.step("perf", "install the performance benchmark").dependOn(&install_perf.step);

    const native_cli, const cli_output = foundationLibrary(b, foundation, target, cross, "h3cli", "foundation-h3cli", &.{
        "src/main.fn",
    }, true);
    const cli_archive = cli_output.path(b, "lib/libfotone_h3cli.a");
    b.step("foundation-h3cli", "build the Foundation HTTP/3 CLI").dependOn(&native_cli.step);

    const h3_mod = b.createModule(.{ .root_source_file = b.path("net/h3.zig"), .target = target, .optimize = optimize, .link_libc = true });
    h3_mod.addIncludePath(b.path("net"));
    h3_mod.addIncludePath(.{ .cwd_relative = b.pathJoin(&.{ quic, "include" }) });
    for (net_archives) |a| h3_mod.addObjectFile(.{ .cwd_relative = b.pathJoin(&.{ quic_lib, a }) });
    h3_mod.linkSystemLibrary("gnutls", .{});
    h3_mod.linkSystemLibrary("glib-2.0", .{});
    h3_mod.addObjectFile(net_archive);
    h3_mod.addObjectFile(streams_archive);
    h3_mod.addObjectFile(cli_archive);
    h3_mod.addCSourceFile(.{ .file = b.path("h3cli/native/main.c"), .flags = &.{} });
    const h3 = b.addExecutable(.{ .name = "fotone-h3", .root_module = h3_mod });
    h3.step.dependOn(&quic_build.step);
    const install_h3 = b.addInstallArtifact(h3, .{});
    b.getInstallStep().dependOn(&install_h3.step);
    b.step("h3", "install the HTTP/3 client").dependOn(&install_h3.step);

    const engine_mod = b.createModule(.{ .root_source_file = b.path("engine/engine.zig"), .target = target, .optimize = optimize, .pic = true, .link_libc = true });
    engine_mod.addIncludePath(b.path("engine"));
    engine_mod.linkSystemLibrary("gobject-2.0", .{});

    const proxy_mod = webviewModule(b, "proxy/proxy.zig", target, optimize, src, out, ocdm);
    proxy_mod.addIncludePath(b.path("proxy"));
    proxy_mod.addImport("engine", engine_mod);
    proxy_mod.addOptions("options", flavor(b, false));
    proxy_mod.linkLibrary(webview);
    const proxy = b.addLibrary(.{
        .name = "webkitgtk-6.0",
        .linkage = .dynamic,
        .version = .{ .major = 4, .minor = 0, .patch = 0 },
        .root_module = proxy_mod,
        .use_llvm = true,
    });
    proxy.setVersionScript(b.path("proxy/symbols.map"));
    proxy_mod.linkSystemLibrary("WPEWebKit-2.0", .{ .use_pkg_config = .no, .needed = true });
    b.installArtifact(proxy);

    const jsc_mod = b.createModule(.{ .root_source_file = b.path("proxy/jsc.zig"), .target = target, .optimize = optimize, .pic = true, .link_libc = true });
    jsc_mod.addLibraryPath(.{ .cwd_relative = b.pathJoin(&.{ out, "stage", "usr", "local", "lib" }) });
    jsc_mod.linkSystemLibrary("WPEWebKit-2.0", .{ .use_pkg_config = .no, .needed = true });
    const jsc = b.addLibrary(.{
        .name = "javascriptcoregtk-6.0",
        .linkage = .dynamic,
        .version = .{ .major = 1, .minor = 0, .patch = 0 },
        .root_module = jsc_mod,
        .use_llvm = true,
    });
    b.installArtifact(jsc);

    const gtk3 = b.option(bool, "gtk3", "build the WebKit2GTK 4.1 libraries and the GTK 3 compat tool") orelse true;
    if (gtk3) {
        const proxy3_mod = proxy3Module(b, target, optimize, out, engine_mod, platform);
        const proxy3 = b.addLibrary(.{
            .name = "webkit2gtk-4.1",
            .linkage = .dynamic,
            .version = .{ .major = 0, .minor = 0, .patch = 0 },
            .root_module = proxy3_mod,
            .use_llvm = true,
        });
        proxy3.setVersionScript(b.path("proxy/symbols3.map"));
        b.installArtifact(proxy3);

        const jsc3 = b.addLibrary(.{
            .name = "javascriptcoregtk-4.1",
            .linkage = .dynamic,
            .version = .{ .major = 0, .minor = 0, .patch = 0 },
            .root_module = jsc_mod,
            .use_llvm = true,
        });
        b.installArtifact(jsc3);
    }

    for ([_]struct { name: []const u8, gtk: []const u8, gtk3: bool }{
        .{ .name = "fotone-compat", .gtk = "gtk4", .gtk3 = false },
        .{ .name = "fotone-compat3", .gtk = "gtk+-3.0", .gtk3 = true },
    }) |v| {
        if (v.gtk3 and !gtk3) continue;
        const compat_mod = b.createModule(.{ .root_source_file = b.path("compat/main.zig"), .target = target, .optimize = optimize, .link_libc = true });
        compat_mod.addIncludePath(b.path("compat"));
        compat_mod.linkSystemLibrary(v.gtk, .{});
        const compat_options = b.addOptions();
        compat_options.addOption(bool, "gtk3", v.gtk3);
        compat_mod.addOptions("options", compat_options);
        b.installArtifact(b.addExecutable(.{ .name = v.name, .root_module = compat_mod, .use_llvm = true }));
    }

    const sandbox_script = b.path("fotone-sandbox/build.sh");
    const sandbox = b.addSystemCommand(&.{ b.pathFromRoot("fotone-sandbox/build.sh"), foundation });
    sandbox.addFileInput(sandbox_script);
    sandbox.addDirectoryArg(b.path("fotone-sandbox"));
    for ([_][]const u8{
        "foundation.package",
        "foundation.lock",
        "native/linux.c",
        "src/filter.fn",
        "src/landlock.fn",
        "src/main.fn",
        "src/paths.fn",
    }) |path| sandbox.addFileInput(b.path(b.pathJoin(&.{ "fotone-sandbox", path })));
    const sandbox_target = b.fmt("{s}-linux-musl", .{arch});
    sandbox.setEnvironmentVariable("CC", b.fmt("{s} cc -target {s}", .{ b.graph.zig_exe, sandbox_target }));
    const sandbox_exe = sandbox.addOutputFileArg("fotone-sandbox");
    const install_sandbox = b.addInstallFileWithDir(sandbox_exe, .prefix, "libexec/wpe-webkit-2.0/fotone-sandbox");
    b.getInstallStep().dependOn(&install_sandbox.step);
    b.step("sandbox", "install the Linux sandbox launcher").dependOn(&install_sandbox.step);

    const bump_mod = b.createModule(.{ .root_source_file = b.path("bump/main.zig"), .target = target, .optimize = optimize, .link_libc = true });
    bump_mod.addIncludePath(b.path("bump"));
    bump_mod.linkSystemLibrary("libsoup-3.0", .{});
    const bump = b.addRunArtifact(b.addExecutable(.{ .name = "fotone-bump", .root_module = bump_mod, .use_llvm = true }));
    bump.setCwd(b.path("."));
    b.step("bump", "move the upstream pin to the newest stable WPE WebKit release").dependOn(&bump.step);

    const t = b.addTest(.{ .root_module = platformModule(b, "platform/fotone.zig", target, optimize, src, out, ocdm), .use_llvm = true });
    t.root_module.addObjectFile(platform_archive);
    const wt_mod = webviewModule(b, "webview/sitwebview.zig", target, optimize, src, out, ocdm);
    linkWebviewFoundation(b, wt_mod, webview_archive);
    wt_mod.addObjectFile(webapp_archive);
    wt_mod.addObjectFile(print_archive);
    wt_mod.linkLibrary(platform);
    const wt = b.addTest(.{ .root_module = wt_mod, .use_llvm = true });
    const pt_mod = webviewModule(b, "proxy/proxy.zig", target, optimize, src, out, ocdm);
    pt_mod.addIncludePath(b.path("proxy"));
    pt_mod.addImport("engine", engine_mod);
    pt_mod.linkLibrary(webview);
    pt_mod.addOptions("options", flavor(b, false));
    const pt = b.addTest(.{ .root_module = pt_mod, .use_llvm = true });
    const test_step = b.step("test", "run tests");
    test_step.dependOn(&b.addRunArtifact(pt).step);
    if (gtk3) test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = proxy3Module(b, target, optimize, out, engine_mod, platform), .use_llvm = true })).step);
    test_step.dependOn(&b.addRunArtifact(t).step);
    test_step.dependOn(&b.addRunArtifact(wt).step);
    const webview_test = b.addSystemCommand(&.{ foundation, "test" });
    webview_test.addDirectoryArg(b.path("webview"));
    webview_test.addArgs(&.{ "--backend", "c", "--native" });
    webview_test.addFileArg(b.path("webview/tests/desktop.c"));
    webview_test.addArg("--native");
    webview_test.addFileArg(b.path("webview/tests/permissions.c"));
    webview_test.addArg("--native");
    webview_test.addFileArg(b.path("webview/tests/accent.c"));
    webview_test.addArg("--native");
    webview_test.addFileArg(b.path("webview/tests/settings.c"));
    webview_test.addArg("--native");
    webview_test.addFileArg(b.path("webview/tests/services.c"));
    webview_test.addArg("--native");
    webview_test.addFileArg(b.path("webview/tests/translate.c"));
    webview_test.addArg("--native");
    webview_test.addFileArg(b.path("webview/tests/passwords.c"));
    test_step.dependOn(&webview_test.step);
    b.step("test-foundation-webview", "run the Foundation webview tests").dependOn(&webview_test.step);
    const sandbox_test = b.addSystemCommand(&.{ foundation, "test" });
    sandbox_test.addDirectoryArg(b.path("fotone-sandbox"));
    sandbox_test.addArgs(&.{ "--backend", "c", "--native" });
    sandbox_test.addFileArg(b.path("fotone-sandbox/tests/memory.c"));
    test_step.dependOn(&sandbox_test.step);
    b.step("test-sandbox", "run the Linux sandbox tests").dependOn(&sandbox_test.step);
    const hooks_test_mod = b.createModule(.{ .root_source_file = b.path("hooks/hooks.zig"), .target = target, .optimize = .ReleaseFast, .pic = true, .link_libc = true });
    hooks_test_mod.addImport("webgpu", webgpu_mod);
    hooks_test_mod.addImport("net", net_test_mod);
    const hooks_test = b.addTest(.{ .root_module = hooks_test_mod });
    hooks_test.step.dependOn(&quic_build.step);
    test_step.dependOn(&b.addRunArtifact(hooks_test).step);
    const memory_test = b.addSystemCommand(&.{ foundation, "test" });
    memory_test.addDirectoryArg(b.path("hooks"));
    memory_test.addArgs(&.{ "--backend", "c", "--native" });
    memory_test.addFileArg(b.path("hooks/tests/dns.c"));
    test_step.dependOn(&memory_test.step);
    b.step("test-foundation-hooks", "run the Foundation WebKit hook tests").dependOn(&memory_test.step);
    const dns_mod = b.createModule(.{ .target = target, .optimize = optimize, .link_libc = true });
    dns_mod.addCSourceFile(.{ .file = b.path("net/dns.c"), .flags = &.{} });
    dns_mod.addCSourceFile(.{ .file = b.path("net/dns-test.c"), .flags = &.{} });
    dns_mod.linkSystemLibrary("gio-2.0", .{});
    dns_mod.linkSystemLibrary("m", .{ .use_pkg_config = .no });
    dns_mod.addObjectFile(hooks_archive);
    const dns_test = b.addRunArtifact(b.addExecutable(.{ .name = "fotone-dns-test", .root_module = dns_mod }));
    test_step.dependOn(&dns_test.step);
    b.step("test-dns", "run the DNS resolver tests").dependOn(&dns_test.step);

    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = webgpu_mod })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = ocdm_mod, .use_llvm = true })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = bump_mod, .use_llvm = true })).step);
    const perf_test, _ = perfCommand(b, foundation, "fotone-perf-tests", "test");
    perf_test.addFileInput(b.path("fotone-perf/tests/perf.fn"));
    test_step.dependOn(&perf_test.step);
    b.step("test-perf", "run the performance benchmark tests").dependOn(&perf_test.step);
    const net_test = b.step("test-net", "run the HTTP/3 tests");
    const h3_test_mod = b.createModule(.{ .root_source_file = b.path("net/h3.zig"), .target = target, .optimize = optimize, .link_libc = true });
    h3_test_mod.addIncludePath(b.path("net"));
    h3_test_mod.addIncludePath(.{ .cwd_relative = b.pathJoin(&.{ quic, "include" }) });
    for (net_archives) |lib| h3_test_mod.addObjectFile(.{ .cwd_relative = b.pathJoin(&.{ quic_lib, lib }) });
    h3_test_mod.linkSystemLibrary("gnutls", .{});
    h3_test_mod.linkSystemLibrary("glib-2.0", .{});
    h3_test_mod.addObjectFile(net_archive);
    h3_test_mod.addObjectFile(streams_archive);
    for ([_]*std.Build.Module{ h3_test_mod, net_test_mod }) |m| {
        const unit = b.addTest(.{ .root_module = m });
        unit.step.dependOn(&quic_build.step);
        const unit_run = b.addRunArtifact(unit);
        net_test.dependOn(&unit_run.step);
        test_step.dependOn(&unit_run.step);
    }
}
