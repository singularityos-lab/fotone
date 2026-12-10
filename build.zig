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

fn platformModule(b: *std.Build, root: ?[]const u8, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, src: []const u8, out: []const u8, ocdm: *std.Build.Step.Compile) *std.Build.Module {
    const mod = b.createModule(.{
        .root_source_file = if (root) |path| b.path(path) else null,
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

fn webviewModule(b: *std.Build, root: ?[]const u8, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, src: []const u8, out: []const u8, ocdm: *std.Build.Step.Compile) *std.Build.Module {
    return toolkitModule(b, root, target, optimize, src, out, ocdm, b.path("webview"), "sit-1");
}

fn toolkitModule(b: *std.Build, root: ?[]const u8, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, src: []const u8, out: []const u8, ocdm: *std.Build.Step.Compile, webview: std.Build.LazyPath, toolkit: []const u8) *std.Build.Module {
    const mod = platformModule(b, root, target, optimize, src, out, ocdm);
    mod.addIncludePath(.{ .cwd_relative = b.pathJoin(&.{ out, "stage", "usr", "local", "include", "wpe-webkit-2.0" }) });
    mod.addIncludePath(webview);
    mod.linkSystemLibrary(toolkit, .{});
    mod.linkSystemLibrary("libsoup-3.0", .{});
    mod.linkSystemLibrary("libsecret-1", .{});
    return mod;
}

fn flavor(b: *std.Build, gtk3: bool) *std.Build.Step.Options {
    const o = b.addOptions();
    o.addOption(bool, "gtk3", gtk3);
    return o;
}

fn linkProxyEntrypoints(b: *std.Build, mod: *std.Build.Module, entrypoints: std.Build.LazyPath) void {
    mod.addObjectFile(entrypoints);
    mod.addCSourceFile(.{ .file = b.path("proxy/loader.c"), .flags = &.{} });
}

fn proxy3Module(b: *std.Build, root: ?[]const u8, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, out: []const u8, platform: *std.Build.Step.Compile, proxy_archive: std.Build.LazyPath, print_archive: std.Build.LazyPath, legacy_archive: std.Build.LazyPath, entrypoints: std.Build.LazyPath) *std.Build.Module {
    const lib = b.pathJoin(&.{ out, "stage", "usr", "local", "lib" });
    const mod = b.createModule(.{ .root_source_file = if (root) |file| b.path(file) else null, .target = target, .optimize = optimize, .pic = true, .link_libc = true });
    mod.addIncludePath(.{ .cwd_relative = b.pathJoin(&.{ out, "stage", "usr", "local", "include", "wpe-webkit-2.0" }) });
    mod.addIncludePath(.{ .cwd_relative = b.pathJoin(&.{ out, "stage", "usr", "local", "include", "wpe-webkit-2.0", "wpe-platform" }) });
    mod.addIncludePath(b.path("platform"));
    mod.addIncludePath(b.path("proxy"));
    mod.addLibraryPath(.{ .cwd_relative = lib });
    mod.addRPath(.{ .cwd_relative = lib });
    mod.linkLibrary(platform);
    mod.addObjectFile(proxy_archive);
    mod.addObjectFile(print_archive);
    mod.addObjectFile(legacy_archive);
    linkProxyEntrypoints(b, mod, entrypoints);
    mod.addCSourceFile(.{ .file = b.path("proxy/legacy/varargs.c"), .flags = &.{} });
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
    const source = if (archives == null) "net/h3.zig" else "net/pool-test.zig";
    const m = b.createModule(.{ .root_source_file = b.path(source), .target = target, .optimize = .ReleaseFast, .pic = true, .link_libc = true });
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
        "src/baseline.fn", "src/bundle.fn",
        "src/decimal.fn", "src/io.fn", "src/native.fn",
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
    const run = foundationRun(b, compiler, target, cross, b.path(project), hidden);
    for ([_][]const u8{ "foundation.package", "foundation.lock" }) |file|
        run.addFileInput(b.path(b.pathJoin(&.{ project, file })));
    for (sources) |file|
        run.addFileInput(b.path(b.pathJoin(&.{ project, file })));
    return .{ run, run.addOutputDirectoryArg(name) };
}

fn foundationRun(
    b: *std.Build,
    compiler: []const u8,
    target: std.Build.ResolvedTarget,
    cross: Cross,
    project: std.Build.LazyPath,
    hidden: bool,
) *std.Build.Step.Run {
    const script = "tools/foundation-library.sh";
    const run = b.addSystemCommand(&.{ b.pathFromRoot(script), compiler });
    run.addFileInput(b.path(script));
    run.addDirectoryArg(project);
    if (cross.sysroot != null) {
        cross.autotools(b, run, cross.foundation_clang);
    } else if (!target.query.isNative()) {
        const triple = target.query.zigTriple(b.allocator) catch @panic("out of memory");
        run.setEnvironmentVariable("CC", b.fmt("{s} cc -target {s}", .{ b.graph.zig_exe, triple }));
    }
    if (hidden) run.setEnvironmentVariable("FOTONE_NATIVE_CFLAGS", "-fvisibility=hidden");
    return run;
}

fn gtkFlavour(b: *std.Build, names: []const u8, project: []const u8, sources: []const []const u8) std.Build.LazyPath {
    const script = "tools/gtk-flavour.sh";
    const run = b.addSystemCommand(&.{ "sh", b.pathFromRoot(script) });
    run.addFileInput(b.path(script));
    run.addFileArg(.{ .cwd_relative = names });
    run.addDirectoryArg(b.path(project));
    for ([_][]const u8{ "foundation.package", "foundation.lock" }) |file|
        run.addFileInput(b.path(b.pathJoin(&.{ project, file })));
    for (sources) |file|
        run.addFileInput(b.path(b.pathJoin(&.{ project, file })));
    return run.addOutputDirectoryArg(std.fs.path.basename(project));
}

fn gtkLibrary(
    b: *std.Build,
    compiler: []const u8,
    target: std.Build.ResolvedTarget,
    cross: Cross,
    names: []const u8,
    project: []const u8,
    name: []const u8,
    sources: []const []const u8,
    hidden: bool,
) struct { std.Build.LazyPath, std.Build.LazyPath } {
    const root = gtkFlavour(b, names, project, sources);
    return .{ root, foundationRun(b, compiler, target, cross, root, hidden).addOutputDirectoryArg(name) };
}

fn sitNames(b: *std.Build, cross: Cross) []const u8 {
    const prefix = if (cross.sysroot) |root| b.pathJoin(&.{ root, "usr" }) else prefix: {
        var code: u8 = undefined;
        const found = b.runAllowFail(&.{ "pkg-config", "--variable=prefix", "sit-1" }, &code, .ignore) catch "/usr";
        break :prefix std.mem.trim(u8, found, " \n");
    };
    const table = b.pathJoin(&.{ prefix, "share", "sit-1", "migrate", "names.tsv" });
    std.Io.Dir.accessAbsolute(b.graph.io, table, .{}) catch
        return b.pathJoin(&.{ prefix, "include", "sit-1", "compat", "gtk", "gtksitcompat.h" });
    return table;
}

fn foundationObject(b: *std.Build, archive: std.Build.LazyPath, name: []const u8) std.Build.LazyPath {
    // The WebKit hook group already includes the Foundation runtime.
    const extract = b.addSystemCommand(&.{ "sh", "-ec",
        \\ "$1" ar p "$2" foundation.o > "$3"
    , "extract-foundation", b.graph.zig_exe });
    extract.addFileArg(archive);
    return extract.addOutputFileArg(name);
}

fn linkWebviewFoundation(b: *std.Build, mod: *std.Build.Module, webview: std.Build.LazyPath, output: std.Build.LazyPath, assets: std.Build.LazyPath) void {
    mod.addIncludePath(output.path(b, "include"));
    mod.addCSourceFile(.{ .file = webview.path(b, "tests/native-layout.c"), .flags = &.{ "-std=c23", "-fvisibility=hidden" } });
    mod.addObjectFile(output.path(b, "lib/libfotone_webview.a"));
    mod.addObjectFile(assets);
    mod.linkSystemLibrary("m", .{ .use_pkg_config = .no });
    mod.linkSystemLibrary("dl", .{ .use_pkg_config = .no });
}

fn linkOcdm(mod: *std.Build.Module, archive: std.Build.LazyPath) void {
    mod.linkSystemLibrary("gstreamer-1.0", .{});
    mod.linkSystemLibrary("gio-2.0", .{});
    mod.linkSystemLibrary("nettle", .{});
    mod.addObjectFile(archive);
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

    const foundation = b.option([]const u8, "foundation", "Foundation self-hosted compiler") orelse "foundationc-selfhost";
    const build_lower = b.addSystemCommand(&.{ b.pathFromRoot("webgpu/lower/build.sh"), foundation });
    build_lower.addDirectoryArg(b.path("webgpu/lower"));
    for ([_][]const u8{
        "build.sh", "foundation.package", "foundation.lock", "src/header.fn", "src/main.fn",
    }) |path| build_lower.addFileInput(b.path(b.pathJoin(&.{ "webgpu/lower", path })));
    const lower_target = b.fmt("{s}-linux-musl", .{@tagName(b.graph.host.result.cpu.arch)});
    build_lower.setEnvironmentVariable("CC", b.fmt("{s} cc -target {s}", .{ b.graph.zig_exe, lower_target }));
    const lower = std.Build.Step.Run.create(b, "lower the WebKit WebGPU headers");
    lower.addFileArg(build_lower.addOutputFileArg("fotone-lower"));
    b.step("webgpu-header", "lower the WebKit WebGPU headers").dependOn(&lower.step);
    const lowered = lower.addOutputFileArg("webkit_webgpu.h");
    lower.addFileArg(.{ .cwd_relative = b.pathJoin(&.{ src, "Source", "WebGPU", "WebGPU", "WebGPU.h" }) });
    lower.addFileArg(.{ .cwd_relative = b.pathJoin(&.{ src, "Source", "WebGPU", "WebGPU", "WebGPUExt.h" }) });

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

    _, const webgpu_output = foundationLibrary(b, foundation, target, cross, "webgpu", "foundation-webgpu", &.{
        "src/adapter.fn", "src/binding-layouts.fn", "src/binding.fn",
        "src/blocks.fn", "src/buffer.fn", "src/dawn.fn", "src/delivery.fn",
        "src/device-errors.fn", "src/device-layouts.fn", "src/device.fn",
        "src/descriptor-layouts.fn", "src/dispatch.fn", "src/encoder.fn",
        "src/features.fn", "src/instance.fn", "src/limits.fn",
        "src/native.fn", "src/pass-layouts.fn", "src/pass.fn",
        "src/pipeline-layouts.fn", "src/pipeline.fn", "src/queue.fn",
        "src/resource.fn", "src/shader-layouts.fn", "src/shader.fn",
        "src/surface.fn", "src/swapchain-native.fn", "src/swapchain.fn",
        "src/texture-formats.fn",
        "src/transfer.fn",
        "src/wtf-string.fn", "src/xr.fn",
    }, false);
    const webgpu_archive = webgpu_output.path(b, "lib/libfotone_webgpu.a");
    const webgpu_object = foundationObject(b, webgpu_archive, "fotone-webgpu.o");

    const native_hooks, const hooks_output = foundationLibrary(b, foundation, target, cross, "hooks", "foundation-hooks", &.{
        "src/bytecode.fn", "src/cache-hash.fn", "src/cache-report.fn",
        "src/dns.fn", "src/hid.fn", "src/media-caps.fn", "src/media-client.fn",
        "src/media-frame.fn", "src/media-payload.fn", "src/media-reader.fn",
        "src/media-state.fn", "src/media-stream.fn", "src/media-wire.fn",
        "src/memory.fn", "src/proc.fn", "src/va-bitstream.fn",
        "src/va-decode-buffer.fn", "src/va-decode-lists.fn",
        "src/va-decode-order.fn", "src/va-decode-params.fn", "src/va-decode-records.fn",
        "src/va-decode-sequence.fn", "src/va-decode-slice.fn",
        "src/va-decode-weights.fn", "src/va-decoder-context.fn", "src/va-decoder-image.fn",
        "src/va-decoder-submit.fn", "src/va-decoder-units.fn", "src/va-decoder.fn",
        "src/va-device.fn",
        "src/va-encode-frame.fn", "src/va-encode-output.fn", "src/va-encoder.fn",
        "src/va-nal.fn", "src/va-parameters.fn", "src/va-pixels.fn",
    }, false);
    const hooks_archive = hooks_output.path(b, "lib/libfotone_foundation_hooks.a");
    b.step("foundation-hooks", "build the Foundation WebKit hooks").dependOn(&native_hooks.step);

    _, const dns_output = foundationLibrary(b, foundation, target, cross, "net-dns", "foundation-dns", &.{
        "src/cache.fn", "src/delegate.fn", "src/resolver.fn",
    }, true);
    const dns_object = foundationObject(b, dns_output.path(b, "lib/libfotone_dns.a"), "fotone-dns.o");

    const native_net, const net_output = foundationLibrary(b, foundation, target, cross, "net", "foundation-net", &.{
        "src/routes.fn",
    }, true);
    const net_archive = net_output.path(b, "lib/libfotone_net.a");
    b.step("foundation-net", "build the Foundation HTTP/3 route policy").dependOn(&native_net.step);

    const native_pool, const pool_output = foundationLibrary(b, foundation, target, cross, "net-pool", "foundation-pool", &.{
        "src/entry.fn", "src/events.fn", "src/host.fn", "src/process.fn", "src/registry.fn", "src/route-table.fn", "src/routes.fn", "src/storage.fn", "src/tasks.fn", "src/worker.fn",
    }, true);
    const pool_archive = pool_output.path(b, "lib/libfotone_pool.a");
    const pool_object = foundationObject(b, pool_archive, "fotone-pool.o");
    b.step("foundation-pool", "build the Foundation HTTP/3 worker").dependOn(&native_pool.step);

    const native_streams, const streams_output = foundationLibrary(b, foundation, target, cross, "net-streams", "foundation-streams", &.{
        "src/batch.fn", "src/callbacks.fn", "src/connection.fn", "src/connection-storage.fn", "src/http3.fn", "src/lifecycle.fn", "src/packet-io.fn", "src/packets.fn", "src/quic-events.fn", "src/quic-setup.fn", "src/quic.fn", "src/response.fn", "src/socket.fn", "src/submission.fn", "src/transport.fn",
    }, true);
    const streams_archive = streams_output.path(b, "lib/libfotone_streams.a");
    b.step("foundation-streams", "build the Foundation HTTP/3 streams").dependOn(&native_streams.step);

    const hooks = b.addLibrary(.{
        .name = "fotone-hooks",
        .linkage = .static,
        .root_module = b.createModule(.{ .target = target, .optimize = .ReleaseFast, .pic = true, .link_libc = true }),
    });
    hooks.root_module.addIncludePath(.{ .cwd_relative = b.pathJoin(&.{ dawn_out, "gen", "include" }) });
    hooks.root_module.addCSourceFile(.{ .file = b.path("webgpu/native/blocks.c"), .flags = &.{} });
    hooks.root_module.addCSourceFile(.{ .file = b.path("webgpu/native/aggregates.c"), .flags = &.{} });
    hooks.root_module.addCSourceFile(.{ .file = b.path("webgpu/native/swapchain.c"), .flags = &.{} });
    hooks.root_module.addObjectFile(webgpu_object);
    hooks.root_module.addObjectFile(dns_object);
    hooks.root_module.addObjectFile(pool_object);
    hooks.root_module.linkSystemLibrary("gio-2.0", .{});
    const net_test_mod = netModule(b, target, quic, quic_lib);
    net_test_mod.addObjectFile(net_archive);
    net_test_mod.addObjectFile(pool_archive);
    net_test_mod.addObjectFile(streams_archive);
    hooks.step.dependOn(&dawn_compile.step);
    hooks.step.dependOn(&quic_build.step);

    const native_ocdm, const ocdm_output = foundationLibrary(b, foundation, target, cross, "ocdm", "foundation-ocdm", &.{
        "src/cenc.fn", "src/clearkey.fn", "src/gstreamer.fn", "src/session-api.fn",
        "src/session-backend.fn", "src/session-callbacks.fn", "src/session-keys.fn",
        "src/session-registry.fn", "src/system.fn", "src/widevine-storage.fn",
        "src/widevine-worker.fn", "src/widevine-sample.fn", "src/widevine-loader.fn",
        "src/widevine-session.fn", "src/widevine-events.fn", "src/widevine-task.fn",
        "src/widevine-file.fn", "src/widevine-host.fn", "src/widevine-call.fn",
    }, false);
    b.step("foundation-ocdm", "build the Foundation OCDM archive").dependOn(&native_ocdm.step);

    const ocdm_archive = ocdm_output.path(b, "lib/libfotone_ocdm.a");
    const ocdm_mod = b.createModule(.{ .target = target, .optimize = optimize, .pic = true, .link_libc = true });
    linkOcdm(ocdm_mod, ocdm_archive);
    const ocdm = b.addLibrary(.{
        .name = "ocdm",
        .linkage = .dynamic,
        .version = .{ .major = 1, .minor = 0, .patch = 0 },
        .root_module = ocdm_mod,
        .use_llvm = true,
    });
    ocdm.setVersionScript(b.path("ocdm/ocdm.map"));
    ocdm.forceUndefinedSymbol("opencdm_construct_session");
    const install_ocdm = b.addInstallArtifact(ocdm, .{});
    b.getInstallStep().dependOn(&install_ocdm.step);
    b.step("ocdm", "install the OpenCDM library").dependOn(&install_ocdm.step);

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
    const native_streams_lib = b.pathJoin(&.{ out, "libfotone-streams.a" });
    configure.step.dependOn(placeFile(b, streams_archive, native_streams_lib));
    configure.addArg(b.fmt("-DFOTONE_NET_LIBS={s};{s};{s}", .{ native_streams_lib, native_net_lib, net_libs }));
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

    const native_platform, const platform_output = foundationLibrary(b, foundation, target, cross, "platform", "foundation-platform", &.{ "src/display-drm.fn", "src/display-egl.fn", "src/display-type.fn", "src/display.fn", "src/screen-type.fn", "src/screen.fn", "src/toplevel.fn", "src/type.fn", "src/view-accessible.fn", "src/view-cursor.fn", "src/view-type.fn", "src/view.fn" }, false);
    const platform_archive = platform_output.path(b, "lib/libfotone_platform.a");
    b.step("foundation-platform", "build the Foundation platform archive").dependOn(&native_platform.step);
    const platform = b.addLibrary(.{
        .name = "fotone",
        .linkage = .dynamic,
        .version = .{ .major = 0, .minor = 1, .patch = 0 },
        .root_module = platformModule(b, null, target, optimize, src, out, ocdm),
        .use_llvm = true,
    });
    platform.root_module.addObjectFile(platform_archive);
    platform.forceUndefinedSymbol("fotone_display_new");
    platform.setVersionScript(b.path("platform/fotone.map"));
    platform.installHeader(b.path("platform/fotone.h"), "fotone/fotone.h");
    const install_platform = b.addInstallArtifact(platform, .{});
    b.getInstallStep().dependOn(&install_platform.step);
    b.step("platform", "install the WPE platform library").dependOn(&install_platform.step);

    const webview_sources = [_][]const u8{
        "src/a11y.fn", "src/accent.fn", "src/authenticator.fn", "src/contact-store.fn", "src/contact-menu.fn", "src/contacts.fn", "src/context-menu.fn", "src/desktop.fn", "src/display-bindings.fn", "src/extension-bootstrap.fn", "src/extension-content.fn", "src/extension-host.fn", "src/extension-json.fn", "src/extension-manifest.fn", "src/extension-messaging.fn", "src/extension-registry.fn", "src/extension-resource.fn", "src/extension-rules.fn", "src/extension-storage.fn", "src/extension-tabs.fn", "src/form.fn", "src/frames.fn", "src/http-auth.fn", "src/input.fn", "src/lifecycle.fn",
        "src/devtools.fn", "src/devtools-frontend.fn", "src/devtools-host.fn", "src/devtools-transport.fn", "src/devtools-ui.fn", "src/devtools-window.fn",
        "src/memory.fn", "src/native.fn", "src/notification.fn", "src/option-menu.fn",
        "src/passwords.fn", "src/password-store.fn", "src/password-webkit.fn",
        "src/permissions.fn", "src/permission-portal.fn", "src/permission-request.fn",
        "src/rule-action.fn", "src/rule-converter.fn", "src/rule-json.fn", "src/rule-pattern.fn", "src/rule-resources.fn", "src/rule-store.fn", "src/rule-trigger.fn", "src/script-dialog.fn", "src/proc.fn", "src/web-events.fn", "src/window.fn",
        "src/services.fn", "src/nearby.fn", "src/settings.fn", "src/sites.fn", "src/site-table.fn", "src/site-webkit.fn", "src/translate.fn", "src/translation-transport.fn", "src/widevine-archive.fn", "src/widevine-consent.fn", "src/widevine-offer.fn", "src/widevine-package.fn", "src/widevine-transport.fn", "src/widget-api.fn", "src/widget-attach.fn", "src/widget-lifecycle.fn", "src/widget-native.fn", "src/sit-view.fn", "src/sit-public.fn",
    };
    const webview_native = [_][]const u8{ "sitwebview.h", "webview.h", "tests/native-layout.c" };
    const native_webview, const webview_output = foundationLibrary(b, foundation, target, cross, "webview", "foundation-webview", &webview_sources, false);
    const assets_script = "tools/devtools-assets.sh";
    const native_assets = b.addSystemCommand(&.{ b.pathFromRoot(assets_script), foundation });
    native_assets.addFileInput(b.path(assets_script));
    native_assets.addFileInput(b.path("tools/foundation-library.sh"));
    native_assets.addFileArg(b.path("webview/devtools/host.js"));
    native_assets.addFileArg(b.path("webview/devtools/translator.js"));
    native_assets.addFileArg(b.path("webview/widevine-hook.js"));
    native_assets.addFileArg(b.path("webview/files-bridge.js"));
    native_assets.addFileArg(b.path("webview/extension-shim.js"));
    native_assets.addArg(@tagName(target.result.cpu.arch));
    if (cross.sysroot != null) {
        cross.autotools(b, native_assets, cross.foundation_clang);
    } else if (!target.query.isNative()) {
        const triple = target.query.zigTriple(b.allocator) catch @panic("out of memory");
        native_assets.setEnvironmentVariable("CC", b.fmt("{s} cc -target {s}", .{ b.graph.zig_exe, triple }));
    }
    native_assets.setEnvironmentVariable("FOTONE_NATIVE_CFLAGS", "-fvisibility=hidden");
    const devtools_assets = native_assets.addOutputDirectoryArg("foundation-devtools-assets").path(b, "lib/libfotone_devtools_assets.a");
    const foundation_webview = b.step("foundation-webview", "build the Foundation webview archives");
    foundation_webview.dependOn(&native_webview.step);
    foundation_webview.dependOn(&native_assets.step);

    const webapp_sources = [_][]const u8{ "src/app.fn", "src/icon.fn", "src/install.fn", "src/view.fn" };
    const native_webapp, const webapp_output = foundationLibrary(b, foundation, target, cross, "webview-app", "foundation-webapp", &webapp_sources, false);
    const webapp_archive = webapp_output.path(b, "lib/libfotone_webapp.a");
    b.step("foundation-webapp", "build the Foundation web app archive").dependOn(&native_webapp.step);

    const files_sources = [_][]const u8{ "src/bridge.fn", "src/chooser.fn", "src/consent.fn", "src/decoder.fn", "src/dialog.fn", "src/dispatch.fn", "src/entries.fn", "src/filters.fn", "src/grant-table.fn", "src/grants.fn", "src/io.fn", "src/lifecycle.fn", "src/picker.fn" };
    const native_files, const files_output = foundationLibrary(b, foundation, target, cross, "webview-files", "foundation-files", &files_sources, true);
    const files_archive = files_output.path(b, "lib/libfotone_files.a");
    b.step("foundation-files", "build the Foundation file permissions archive").dependOn(&native_files.step);

    const im_sources = [_][]const u8{ "src/context.fn", "src/lifecycle.fn", "src/native.fn", "src/signals.fn", "src/text.fn", "src/type.fn" };
    const native_im, const im_output = foundationLibrary(b, foundation, target, cross, "webview-im", "foundation-im", &im_sources, true);
    const im_archive = im_output.path(b, "lib/libfotone_im.a");
    b.step("foundation-im", "build the Foundation input method archive").dependOn(&native_im.step);

    const print_sources = [_][]const u8{ "src/job.fn", "src/print.fn" };
    const native_print, const print_output = foundationLibrary(b, foundation, target, cross, "webview-print", "foundation-print", &print_sources, true);
    const print_archive = print_output.path(b, "lib/libfotone_print.a");
    b.step("foundation-print", "build the Foundation print archive").dependOn(&native_print.step);

    const webview_mod = webviewModule(b, null, target, optimize, src, out, ocdm);
    linkWebviewFoundation(b, webview_mod, b.path("webview"), webview_output, devtools_assets);
    webview_mod.addObjectFile(webapp_archive);
    webview_mod.addObjectFile(files_archive);
    webview_mod.addObjectFile(im_archive);
    webview_mod.addObjectFile(print_archive);
    webview_mod.linkLibrary(platform);
    const webview = b.addLibrary(.{
        .name = "sitwebview",
        .linkage = .dynamic,
        .version = .{ .major = 0, .minor = 1, .patch = 0 },
        .root_module = webview_mod,
        .use_llvm = true,
    });
    webview.setVersionScript(b.path("webview/sitwebview.map"));
    webview.forceUndefinedSymbol("sit_web_view_get_type");
    webview.installHeader(b.path("webview/sitwebview.h"), "sit/sitwebview.h");
    const install_webview = b.addInstallArtifact(webview, .{});
    b.getInstallStep().dependOn(&install_webview.step);
    b.installFile("webview/site-exceptions.json", "share/fotone/site-exceptions.json");
    b.installFile("webview/sit-web-view.pc", "lib/pkgconfig/sit-web-view.pc");
    for ([_][]const u8{ "sit-web-view", "wpe-webkit-2.0", "wpe-platform-2.0", "wpe-javascriptcore-2.0" }) |name| {
        for ([_][]const u8{ "vapi", "deps" }) |ext| {
            const file = b.fmt("{s}.{s}", .{ name, ext });
            b.installFile(b.fmt("vapi/{s}", .{file}), b.fmt("share/vala/vapi/{s}", .{file}));
        }
    }

    const native_viewer, const viewer_output = foundationLibrary(b, foundation, target, cross, "viewer", "foundation-viewer", &.{
        "src/main.fn", "src/diagnostics.fn", "src/proc.fn",
    }, false);
    b.step("foundation-viewer", "build the Foundation viewer archive").dependOn(&native_viewer.step);
    const viewer_mod = webviewModule(b, null, target, optimize, src, out, ocdm);
    viewer_mod.addObjectFile(viewer_output.path(b, "lib/libfotone_viewer.a"));
    viewer_mod.linkLibrary(webview);
    viewer_mod.linkLibrary(platform);
    const viewer = b.addExecutable(.{ .name = "fotone-viewer", .root_module = viewer_mod, .use_llvm = true });
    viewer.setLinkerScript(b.addWriteFiles().add("viewer-entry.ld",
        "EXTERN(fotone_viewer_main)\nmain = fotone_viewer_main;\n"));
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

    const h3_mod = b.createModule(.{ .target = target, .optimize = optimize, .link_libc = true });
    for (net_archives) |a| h3_mod.addObjectFile(.{ .cwd_relative = b.pathJoin(&.{ quic_lib, a }) });
    h3_mod.linkSystemLibrary("gnutls", .{});
    h3_mod.linkSystemLibrary("glib-2.0", .{});
    h3_mod.addObjectFile(net_archive);
    h3_mod.addObjectFile(streams_archive);
    h3_mod.addObjectFile(cli_archive);
    const h3 = b.addExecutable(.{ .name = "fotone-h3", .root_module = h3_mod, .use_llvm = true });
    h3.setLinkerScript(b.addWriteFiles().add("h3-entry.ld",
        "EXTERN(fotone_h3_main)\nmain = fotone_h3_main;\n"));
    h3.step.dependOn(&quic_build.step);
    const install_h3 = b.addInstallArtifact(h3, .{});
    b.getInstallStep().dependOn(&install_h3.step);
    b.step("h3", "install the HTTP/3 client").dependOn(&install_h3.step);

    const engine_mod = b.createModule(.{ .root_source_file = b.path("engine/engine.zig"), .target = target, .optimize = optimize, .pic = true, .link_libc = true });
    engine_mod.addIncludePath(b.path("engine"));
    engine_mod.linkSystemLibrary("gobject-2.0", .{});

    const native_proxy, const proxy_output = foundationLibrary(b, foundation, target, cross, "proxy", "foundation-proxy", &.{
        "src/properties.fn", "src/signals.fn", "src/forwarding.fn",
        "src/engine.fn", "src/api.fn", "src/type.fn",
        "src/extra-native.fn", "src/extra-types.fn", "src/extra-objects.fn",
        "src/enum.fn", "src/gtk-enums.fn", "src/gtk-settings.fn", "src/gtk-misc.fn",
        "src/view4.fn", "src/view4-native.fn", "src/view4-class.fn",
        "src/view4-table.fn", "src/view4-image.fn",
        "src/view3-input.fn", "src/view3-input-native.fn", "src/view3-data.fn",
        "src/view3-surface.fn", "src/view3-window.fn", "src/view3-window-native.fn",
        "src/view3.fn", "src/view3-class.fn", "src/view3-host.fn",
        "src/view3-table.fn", "src/view3-image.fn",
    }, false);
    const proxy_archive = proxy_output.path(b, "lib/libfotone_proxy.a");
    b.step("foundation-proxy", "build the Foundation proxy archive").dependOn(&native_proxy.step);

    _, const proxy4_entries = foundationLibrary(b, foundation, target, cross,
        "proxy/gtk4", "foundation-proxy-gtk4", &.{"src/api.fn"}, false);
    const proxy4_object = foundationObject(b,
        proxy4_entries.path(b, "lib/libfotone_proxy_gtk4.a"), "fotone-proxy-gtk4.o");
    const sit_names = b.option([]const u8, "sit-names", "SIT name table (names.tsv or gtksitcompat.h) used to build the GTK 4 web view") orelse sitNames(b, cross);
    const gtk_webview_root, const gtk_webview_output = gtkLibrary(b, foundation, target, cross, sit_names, "webview", "foundation-webview-gtk4", &(webview_sources ++ webview_native), false);
    _, const gtk_webapp_output = gtkLibrary(b, foundation, target, cross, sit_names, "webview-app", "foundation-webapp-gtk4", &webapp_sources, false);
    _, const gtk_files_output = gtkLibrary(b, foundation, target, cross, sit_names, "webview-files", "foundation-files-gtk4", &files_sources, true);
    _, const gtk_im_output = gtkLibrary(b, foundation, target, cross, sit_names, "webview-im", "foundation-im-gtk4", &im_sources, true);
    _, const gtk_print_output = gtkLibrary(b, foundation, target, cross, sit_names, "webview-print", "foundation-print-gtk4", &print_sources, true);
    const gtk_print_archive = gtk_print_output.path(b, "lib/libfotone_print.a");
    const gtk_webview_mod = toolkitModule(b, null, target, optimize, src, out, ocdm, gtk_webview_root, "gtk4");
    linkWebviewFoundation(b, gtk_webview_mod, gtk_webview_root, gtk_webview_output, devtools_assets);
    gtk_webview_mod.addObjectFile(gtk_webapp_output.path(b, "lib/libfotone_webapp.a"));
    gtk_webview_mod.addObjectFile(gtk_files_output.path(b, "lib/libfotone_files.a"));
    gtk_webview_mod.addObjectFile(gtk_im_output.path(b, "lib/libfotone_im.a"));
    gtk_webview_mod.addObjectFile(gtk_print_archive);
    gtk_webview_mod.linkLibrary(platform);
    const gtk_webview = b.addLibrary(.{
        .name = "fotone-webview-gtk4",
        .linkage = .dynamic,
        .version = .{ .major = 0, .minor = 1, .patch = 0 },
        .root_module = gtk_webview_mod,
        .use_llvm = true,
    });
    gtk_webview.setVersionScript(b.path("webview/sitwebview.map"));
    gtk_webview.forceUndefinedSymbol("sit_web_view_get_type");
    const install_gtk_webview = b.addInstallArtifact(gtk_webview, .{ .dest_dir = .{ .override = .{ .custom = "lib/fotone-proxy" } } });
    b.getInstallStep().dependOn(&install_gtk_webview.step);

    const proxy_mod = toolkitModule(b, null, target, optimize, src, out, ocdm, gtk_webview_root, "gtk4");
    linkProxyEntrypoints(b, proxy_mod, proxy4_object);
    proxy_mod.addLibraryPath(gtk_webview.getEmittedBin().dirname());
    proxy_mod.linkSystemLibrary("fotone-webview-gtk4", .{ .use_pkg_config = .no, .needed = true });
    proxy_mod.addObjectFile(proxy_archive);
    proxy_mod.addObjectFile(gtk_print_archive);
    proxy_mod.linkLibrary(platform);
    const proxy = b.addLibrary(.{
        .name = "webkitgtk-6.0",
        .linkage = .dynamic,
        .version = .{ .major = 4, .minor = 0, .patch = 0 },
        .root_module = proxy_mod,
        .use_llvm = true,
    });
    proxy.setVersionScript(b.path("proxy/symbols.map"));
    proxy_mod.linkSystemLibrary("WPEWebKit-2.0", .{ .use_pkg_config = .no, .needed = true });
    const install_proxy = b.step("proxy", "install the WebKitGTK compatibility libraries");
    for ([_]*std.Build.Step{ &install_ocdm.step, &install_platform.step, &install_gtk_webview.step }) |dependency|
        install_proxy.dependOn(dependency);
    const install_proxy_library = b.addInstallArtifact(proxy, .{ .dest_dir = .{ .override = .{ .custom = "lib/fotone-proxy" } } });
    for ([_]*std.Build.Step{ b.getInstallStep(), install_proxy }) |step|
        step.dependOn(&install_proxy_library.step);

    const jsc_mod = b.createModule(.{ .target = target, .optimize = optimize, .pic = true, .link_libc = true });
    jsc_mod.addCSourceFile(.{ .file = b.addWriteFiles().add("jsc.c", ""), .flags = &.{} });
    jsc_mod.addLibraryPath(.{ .cwd_relative = b.pathJoin(&.{ out, "stage", "usr", "local", "lib" }) });
    jsc_mod.linkSystemLibrary("WPEWebKit-2.0", .{ .use_pkg_config = .no, .needed = true });
    const jsc = b.addLibrary(.{
        .name = "javascriptcoregtk-6.0",
        .linkage = .dynamic,
        .version = .{ .major = 1, .minor = 0, .patch = 0 },
        .root_module = jsc_mod,
        .use_llvm = true,
    });
    const install_jsc_library = b.addInstallArtifact(jsc, .{ .dest_dir = .{ .override = .{ .custom = "lib/fotone-proxy" } } });
    for ([_]*std.Build.Step{ b.getInstallStep(), install_proxy }) |step|
        step.dependOn(&install_jsc_library.step);

    const gtk3 = b.option(bool, "gtk3", "build the WebKit2GTK 4.1 libraries and the GTK 3 compat tool") orelse true;
    const proxy3_object = if (gtk3) object: {
        _, const proxy3_entries = foundationLibrary(b, foundation, target, cross,
            "proxy/gtk3", "foundation-proxy-gtk3", &.{"src/api.fn"}, false);
        break :object foundationObject(b,
            proxy3_entries.path(b, "lib/libfotone_proxy_gtk3.a"), "fotone-proxy-gtk3.o");
    } else null;
    const legacy_archive = if (gtk3) foundationLibrary(b, foundation, target, cross, "proxy/legacy", "foundation-proxy-legacy", &.{
        "src/native.fn", "src/javascript.fn", "src/directories.fn",
        "src/context.fn", "src/settings.fn", "src/data-native.fn", "src/data.fn",
        "src/type-support.fn", "src/types.fn", "src/deprecated.fn",
        "src/navigation.fn", "src/objects.fn", "src/custom-widget.fn",
        "src/flags.fn", "src/properties.fn", "src/context-signals.fn",
    }, false)[1].path(b, "lib/libfotone_proxy_legacy.a") else undefined;
    if (gtk3) {
        const proxy3_mod = proxy3Module(b, null, target, optimize, out, platform, proxy_archive, gtk_print_archive, legacy_archive, proxy3_object.?);
        const proxy3 = b.addLibrary(.{
            .name = "webkit2gtk-4.1",
            .linkage = .dynamic,
            .version = .{ .major = 0, .minor = 0, .patch = 0 },
            .root_module = proxy3_mod,
            .use_llvm = true,
        });
        proxy3.setVersionScript(b.path("proxy/symbols3.map"));
        const install_proxy3_library = b.addInstallArtifact(proxy3, .{});
        for ([_]*std.Build.Step{ b.getInstallStep(), install_proxy }) |step|
            step.dependOn(&install_proxy3_library.step);

        const jsc3 = b.addLibrary(.{
            .name = "javascriptcoregtk-4.1",
            .linkage = .dynamic,
            .version = .{ .major = 0, .minor = 0, .patch = 0 },
            .root_module = jsc_mod,
            .use_llvm = true,
        });
        const install_jsc3_library = b.addInstallArtifact(jsc3, .{});
        for ([_]*std.Build.Step{ b.getInstallStep(), install_proxy }) |step|
            step.dependOn(&install_jsc3_library.step);
    }

    for ([_]struct { name: []const u8, gtk: []const u8, gtk3: bool }{
        .{ .name = "fotone-compat", .gtk = "gtk4", .gtk3 = false },
        .{ .name = "fotone-compat3", .gtk = "gtk+-3.0", .gtk3 = true },
    }) |v| {
        if (v.gtk3 and !gtk3) continue;
        const compat_script = b.pathFromRoot("compat/build.sh");
        const compat = b.addSystemCommand(&.{ "sh", compat_script, foundation });
        for ([_][]const u8{
            "compat/build.sh", "tools/foundation-library.sh", "compat/foundation.package",
            "compat/foundation.lock", "compat/src/main.fn", "compat/src/native.fn",
            "compat/src/report.fn", "compat/src/run.fn",
        }) |path| compat.addFileInput(b.path(path));
        compat.addFileInput(b.path(if (v.gtk3) "compat/gtk3.fn" else "compat/gtk4.fn"));
        compat.addFileInput(b.path(if (v.gtk3) "compat/webkit2gtk-4.1.syms" else "compat/webkitgtk-6.0.syms"));
        compat.addDirectoryArg(b.path("compat"));
        compat.addArg(v.gtk);
        if (cross.sysroot != null) {
            cross.autotools(b, compat, cross.foundation_clang);
        } else if (!target.query.isNative()) {
            const triple = target.query.zigTriple(b.allocator) catch @panic("out of memory");
            compat.setEnvironmentVariable("CC", b.fmt("{s} cc -target {s}", .{ b.graph.zig_exe, triple }));
        }
        const install = b.addInstallBinFile(compat.addOutputFileArg(v.name), v.name);
        b.getInstallStep().dependOn(&install.step);
    }

    const sandbox_script = b.path("fotone-sandbox/build.sh");
    const sandbox = b.addSystemCommand(&.{ b.pathFromRoot("fotone-sandbox/build.sh"), foundation });
    sandbox.addFileInput(sandbox_script);
    sandbox.addDirectoryArg(b.path("fotone-sandbox"));
    for ([_][]const u8{
        "foundation.package",
        "foundation.lock",
        "src/command.fn",
        "src/filter.fn",
        "src/landlock.fn",
        "src/linux.fn",
        "src/main.fn",
        "src/paths.fn",
        "src/raw-path.fn",
        "native/raw-path.c",
    }) |path| sandbox.addFileInput(b.path(b.pathJoin(&.{ "fotone-sandbox", path })));
    const sandbox_target = b.fmt("{s}-linux-musl", .{arch});
    sandbox.setEnvironmentVariable("CC", b.fmt("{s} cc -target {s}", .{ b.graph.zig_exe, sandbox_target }));
    const sandbox_exe = sandbox.addOutputFileArg("fotone-sandbox");
    const install_sandbox = b.addInstallFileWithDir(sandbox_exe, .prefix, "libexec/wpe-webkit-2.0/fotone-sandbox");
    b.getInstallStep().dependOn(&install_sandbox.step);
    b.step("sandbox", "install the Linux sandbox launcher").dependOn(&install_sandbox.step);

    const bump_script = b.pathFromRoot("bump/build.sh");
    const build_bump = b.addSystemCommand(&.{ "sh", bump_script, foundation });
    const test_bump = b.addSystemCommand(&.{ "sh", bump_script, foundation });
    for ([_]*std.Build.Step.Run{ build_bump, test_bump }) |command| {
        command.addFileInput(b.path("bump/build.sh"));
        command.addFileInput(b.path("tools/foundation-library.sh"));
        command.addDirectoryArg(b.path("bump"));
        for ([_][]const u8{
            "bump/foundation.package", "bump/foundation.lock",
            "bump/src/main.fn", "bump/src/version.fn",
        }) |path| command.addFileInput(b.path(path));
        if (cross.sysroot != null) {
            cross.autotools(b, command, cross.foundation_clang);
        } else if (!target.query.isNative()) {
            const triple = target.query.zigTriple(b.allocator) catch @panic("out of memory");
            command.setEnvironmentVariable("CC", b.fmt("{s} cc -target {s}", .{ b.graph.zig_exe, triple }));
        }
    }
    const bump = std.Build.Step.Run.create(b, "run fotone-bump");
    bump.addFileArg(build_bump.addOutputFileArg("fotone-bump"));
    build_bump.addArg("build");
    bump.setCwd(b.path("."));
    bump.has_side_effects = true;
    b.step("bump", "update the upstream pin to the newest stable WPE WebKit release").dependOn(&bump.step);
    test_bump.addFileInput(b.path("bump/tests/version.fn"));
    _ = test_bump.addOutputFileArg("fotone-bump.ok");
    test_bump.addArg("test");
    b.step("test-bump", "test the WPE WebKit release pin updater").dependOn(&test_bump.step);

    const t = b.addTest(.{ .root_module = platformModule(b, "platform/fotone.zig", target, optimize, src, out, ocdm), .use_llvm = true });
    t.root_module.addObjectFile(platform_archive);
    const wt_mod = webviewModule(b, "webview/tests.zig", target, optimize, src, out, ocdm);
    linkWebviewFoundation(b, wt_mod, b.path("webview"), webview_output, devtools_assets);
    wt_mod.addObjectFile(webapp_archive);
    wt_mod.addObjectFile(files_archive);
    wt_mod.addObjectFile(im_archive);
    wt_mod.addObjectFile(print_archive);
    wt_mod.linkLibrary(platform);
    const wt = b.addTest(.{ .root_module = wt_mod, .use_llvm = true });
    const pt_mod = toolkitModule(b, "proxy/tests.zig", target, optimize, src, out, ocdm, gtk_webview_root, "gtk4");
    pt_mod.addIncludePath(b.path("proxy"));
    pt_mod.addImport("engine", engine_mod);
    pt_mod.addLibraryPath(gtk_webview.getEmittedBin().dirname());
    pt_mod.linkSystemLibrary("fotone-webview-gtk4", .{ .use_pkg_config = .no, .needed = true });
    pt_mod.addObjectFile(proxy_archive);
    pt_mod.addObjectFile(gtk_print_archive);
    linkProxyEntrypoints(b, pt_mod, proxy4_object);
    pt_mod.linkLibrary(platform);
    pt_mod.addOptions("options", flavor(b, false));
    const pt = b.addTest(.{ .root_module = pt_mod, .use_llvm = true });
    const test_step = b.step("test", "run tests");
    const test_proxy = b.step("test-proxy", "run the WebKitGTK compatibility tests");
    const run_proxy = b.addRunArtifact(pt);
    test_proxy.dependOn(&run_proxy.step);
    if (gtk3) {
        const pt3_mod = proxy3Module(b, "proxy/tests.zig", target, optimize, out,
            platform, proxy_archive, gtk_print_archive, legacy_archive, proxy3_object.?);
        pt3_mod.addImport("engine", engine_mod);
        pt3_mod.addOptions("options", flavor(b, true));
        const pt3 = b.addTest(.{ .root_module = pt3_mod, .use_llvm = true });
        test_proxy.dependOn(&b.addRunArtifact(pt3).step);
    }
    test_step.dependOn(test_proxy);
    const test_platform = b.addRunArtifact(t);
    test_step.dependOn(&test_platform.step);
    b.step("test-platform", "run the platform tests").dependOn(&test_platform.step);
    test_step.dependOn(&b.addRunArtifact(wt).step);
    const webview_test = b.addSystemCommand(&.{ foundation, "test" });
    const webview_test_cc = b.pathFromRoot("tools/foundation-library.sh");
    const default_test_cc = b.graph.environ_map.get("FOUNDATION_C_COMPILER") orelse "cc";
    const test_cc = if (std.mem.eql(u8, default_test_cc, webview_test_cc))
        b.graph.environ_map.get("FOTONE_NATIVE_CC") orelse "cc"
    else
        default_test_cc;
    webview_test.addFileInput(b.path("tools/foundation-library.sh"));
    webview_test.setEnvironmentVariable("FOUNDATION_C_COMPILER", webview_test_cc);
    webview_test.setEnvironmentVariable("FOTONE_NATIVE_CC", test_cc);
    webview_test.setEnvironmentVariable("FOTONE_NATIVE_CFLAGS", "-O0 -ffunction-sections -Wl,--gc-sections");
    const webview_test_lib = b.pathJoin(&.{ out, "stage", "usr", "local", "lib" });
    webview_test.setEnvironmentVariable("FOTONE_WEBVIEW_TEST_LIB", webview_test_lib);
    const webview_test_deps = b.fmt("{s}:{s}", .{ b.getInstallPath(.lib, ""), webview_test_lib });
    const webview_test_path = if (b.graph.environ_map.get("LD_LIBRARY_PATH")) |path|
        b.fmt("{s}:{s}", .{ webview_test_deps, path })
    else
        webview_test_deps;
    webview_test.setEnvironmentVariable("LD_LIBRARY_PATH", webview_test_path);
    webview_test.addDirectoryArg(b.path("webview"));
    webview_test.addArgs(&.{ "--backend", "c", "--native" });
    webview_test.addFileArg(devtools_assets);
    webview_test.addArg("--native");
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
    webview_test.addArgs(&.{ "--native", b.getInstallPath(.lib, "libfotone.so") });
    webview_test.step.dependOn(&install_platform.step);
    webview_test.step.dependOn(&install_ocdm.step);
    test_step.dependOn(&webview_test.step);
    b.step("test-foundation-webview", "run the Foundation webview tests").dependOn(&webview_test.step);
    const sandbox_test = b.addSystemCommand(&.{ foundation, "test" });
    sandbox_test.addDirectoryArg(b.path("fotone-sandbox"));
    sandbox_test.addArgs(&.{ "--backend", "c" });
    test_step.dependOn(&sandbox_test.step);
    b.step("test-sandbox", "run the Linux sandbox tests").dependOn(&sandbox_test.step);
    const hooks_test_mod = b.createModule(.{ .root_source_file = b.path("hooks/hooks.zig"), .target = target, .optimize = .ReleaseFast, .pic = true, .link_libc = true });
    hooks_test_mod.addImport("net", net_test_mod);
    hooks_test_mod.addObjectFile(dns_object);
    hooks_test_mod.addObjectFile(hooks_archive);
    hooks_test_mod.linkSystemLibrary("gio-2.0", .{});
    hooks_test_mod.linkSystemLibrary("m", .{ .use_pkg_config = .no });
    const hooks_test = b.addTest(.{ .root_module = hooks_test_mod });
    hooks_test.step.dependOn(&quic_build.step);
    test_step.dependOn(&b.addRunArtifact(hooks_test).step);
    const memory_test = b.addSystemCommand(&.{ "sh", "-ec",
        \\lib=$(pkg-config --variable=libdir gio-2.0)
        \\exec "$1" test "$2" --backend c --native "$3" \
        \\  --native "$lib/libgio-2.0.so" --native "$lib/libgobject-2.0.so" \
        \\  --native "$lib/libglib-2.0.so"
    , "test-hooks", foundation });
    memory_test.addDirectoryArg(b.path("hooks"));
    memory_test.addFileArg(b.path("hooks/tests/dns.c"));
    test_step.dependOn(&memory_test.step);
    b.step("test-foundation-hooks", "run the Foundation WebKit hook tests").dependOn(&memory_test.step);
    const dns_mod = b.createModule(.{ .target = target, .optimize = optimize, .link_libc = true });
    dns_mod.addObjectFile(dns_object);
    dns_mod.addCSourceFile(.{ .file = b.path("net/dns-test.c"), .flags = &.{} });
    dns_mod.linkSystemLibrary("gio-2.0", .{});
    dns_mod.linkSystemLibrary("m", .{ .use_pkg_config = .no });
    dns_mod.addObjectFile(hooks_archive);
    const dns_test = b.addRunArtifact(b.addExecutable(.{ .name = "fotone-dns-test", .root_module = dns_mod }));
    test_step.dependOn(&dns_test.step);
    b.step("test-dns", "run the DNS resolver tests").dependOn(&dns_test.step);

    const lower_test = b.addSystemCommand(&.{ foundation, "test" });
    lower_test.addDirectoryArg(b.path("webgpu/lower"));
    lower_test.addArgs(&.{ "--backend", "c" });
    b.step("test-webgpu-lower", "run the WebGPU header tests").dependOn(&lower_test.step);
    test_step.dependOn(&lower_test.step);
    const webgpu_test_mod = b.createModule(.{ .root_source_file = b.path("webgpu/webgpu.zig"), .target = target, .link_libc = true });
    webgpu_test_mod.addIncludePath(lowered.dirname());
    webgpu_test_mod.addIncludePath(.{ .cwd_relative = b.pathJoin(&.{ dawn_out, "gen", "include" }) });
    webgpu_test_mod.addCSourceFile(.{ .file = b.path("webgpu/native/blocks.c"), .flags = &.{} });
    webgpu_test_mod.addCSourceFile(.{ .file = b.path("webgpu/native/aggregates.c"), .flags = &.{} });
    webgpu_test_mod.addCSourceFile(.{ .file = b.path("webgpu/native/swapchain.c"), .flags = &.{} });
    const test_webgpu = b.addTest(.{ .root_module = webgpu_test_mod });
    test_webgpu.root_module.addObjectFile(webgpu_archive);
    test_webgpu.root_module.linkSystemLibrary("gio-2.0", .{});
    const run_webgpu = b.addRunArtifact(test_webgpu);
    b.step("test-webgpu", "run the WebGPU adapter tests").dependOn(&run_webgpu.step);
    test_step.dependOn(&run_webgpu.step);

    const cdm_fixture = b.addLibrary(.{
        .name = "fotone-cdm-fixture",
        .linkage = .dynamic,
        .root_module = b.createModule(.{ .root_source_file = b.path("ocdm/widevine-test-module.zig"), .target = target, .optimize = optimize, .pic = true, .link_libc = true }),
        .use_llvm = true,
    });
    const ocdm_test_mod = b.createModule(.{ .root_source_file = b.path("ocdm/ocdm.zig"), .target = target, .optimize = optimize, .pic = true, .link_libc = true });
    ocdm_test_mod.addIncludePath(b.path("ocdm"));
    linkOcdm(ocdm_test_mod, ocdm_archive);
    const ocdm_test_options = b.addOptions();
    ocdm_test_options.addOptionPath("widevine_path", cdm_fixture.getEmittedBin());
    ocdm_test_mod.addOptions("ocdm_test_options", ocdm_test_options);
    const ocdm_test = b.addRunArtifact(b.addTest(.{ .root_module = ocdm_test_mod, .use_llvm = true }));
    test_step.dependOn(&ocdm_test.step);
    b.step("test-ocdm", "run the OCDM tests").dependOn(&ocdm_test.step);
    test_step.dependOn(&test_bump.step);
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
