const std = @import("std");
const wk = @import("wk.zig").c;

const SurfaceSnapshot = extern struct {
    buffers: [*]const wk.WGPUDmaBuf,
    count: usize,
    generation: u32,
};

extern fn wgpuInstanceCreateSurface(wk.WGPUInstance, ?*const wk.WGPUSurfaceDescriptor) ?*Surface;
extern fn wgpuSurfaceRelease(*Surface) void;
extern fn wgpuSurfaceTakeFence(wk.WGPUSurface) c_int;
extern fn fotone_webgpu_surface_replace(*Surface, ?*const wk.WGPUDmaBufArray) void;
extern fn fotone_webgpu_surface_lock(*Surface, *SurfaceSnapshot) void;
extern fn fotone_webgpu_surface_unlock(*Surface) void;
extern fn fotone_webgpu_surface_generation(*Surface) u32;
extern fn fotone_webgpu_surface_store_fence(*Surface, c_int) void;

pub const Surface = opaque {
    fn unref(self: *Surface) void {
        wgpuSurfaceRelease(self);
    }

    fn replace(self: *Surface, list: ?*const wk.WGPUDmaBufArray) void {
        fotone_webgpu_surface_replace(self, list);
    }

    fn lock(self: *Surface) SurfaceSnapshot {
        var snapshot: SurfaceSnapshot = undefined;
        fotone_webgpu_surface_lock(self, &snapshot);
        return snapshot;
    }

    fn unlock(self: *Surface) void {
        fotone_webgpu_surface_unlock(self);
    }

    fn generation(self: *Surface) u32 {
        return fotone_webgpu_surface_generation(self);
    }

    fn storeFence(self: *Surface, fd: c_int) void {
        fotone_webgpu_surface_store_fence(self, fd);
    }
};

test "recreated buffers are duplicated and replaced" {
    var fds: [2]c_int = undefined;
    try std.testing.expectEqual(@as(c_int, 0), std.c.pipe(&fds));
    defer _ = std.c.close(fds[0]);
    defer _ = std.c.close(fds[1]);
    var bufs: [2]wk.WGPUDmaBuf = .{ std.mem.zeroes(wk.WGPUDmaBuf), std.mem.zeroes(wk.WGPUDmaBuf) };
    for (&bufs, 0..) |*b, i| {
        b.width = 64;
        b.height = 32;
        b.fourcc = 0x34325241;
        b.planeCount = 1;
        b.planes[0] = .{ .fd = fds[i], .offset = 0, .stride = 256 };
    }
    const list = wk.WGPUDmaBufArray{ .count = 2, .buffers = &bufs };
    const s = wgpuInstanceCreateSurface(null, null).?;
    s.replace(&list);
    const snapshot = s.lock();
    try std.testing.expectEqual(@as(usize, 2), snapshot.count);
    try std.testing.expect(snapshot.buffers[0].planes[0].fd != fds[0]);
    try std.testing.expectEqual(@as(u32, 256), snapshot.buffers[1].planes[0].stride);
    const first = snapshot.generation;
    s.unlock();
    s.replace(null);
    const cleared = s.lock();
    try std.testing.expectEqual(@as(usize, 0), cleared.count);
    try std.testing.expect(cleared.generation != first);
    s.unlock();
    s.storeFence(std.c.dup(fds[0]));
    try std.testing.expect(wgpuSurfaceTakeFence(@ptrCast(s)) >= 0);
    try std.testing.expectEqual(@as(c_int, -1), wgpuSurfaceTakeFence(@ptrCast(s)));
    s.unref();
}
