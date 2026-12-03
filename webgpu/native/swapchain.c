#define WGPU_SKIP_DECLARATIONS 1
#include <dawn/webgpu.h>
#include <stdbool.h>

typedef struct {
    WGPUSharedTextureMemory memory;
    WGPUTexture texture;
} FotoneSwapSlot;

typedef struct {
    uint32_t width;
    uint32_t height;
    uint32_t format;
    uint32_t plane_count;
    uint64_t modifier;
    struct {
        int32_t fd;
        uint32_t offset;
        uint32_t stride;
    } planes[4];
} FotoneDmaBuf;

void fotone_webgpu_swap_import_native(WGPUProcDeviceImportSharedTextureMemory import,
    WGPUProcSharedTextureMemoryCreateTexture create, WGPUDevice device,
    const FotoneDmaBuf *source, uint64_t usage, uint32_t format,
    size_t view_count, const WGPUTextureFormat *views, FotoneSwapSlot *out)
{
    WGPUSharedTextureMemoryDmaBufPlane planes[4];
    for (size_t i = 0; i < source->plane_count; i++) {
        planes[i] = (WGPUSharedTextureMemoryDmaBufPlane) {
            .fd = source->planes[i].fd,
            .offset = source->planes[i].offset,
            .stride = source->planes[i].stride,
        };
    }
    WGPUSharedTextureMemoryDmaBufDescriptor dma = {
        .chain.sType = WGPUSType_SharedTextureMemoryDmaBufDescriptor,
        .size = { source->width, source->height, 1 },
        .drmFormat = source->format,
        .drmModifier = source->modifier,
        .planeCount = source->plane_count,
        .planes = planes,
    };
    const WGPUSharedTextureMemoryDescriptor desc = {
        .nextInChain = &dma.chain,
        .label = { NULL, WGPU_STRLEN },
    };
    out->memory = import(device, &desc);
    out->texture = NULL;
    if (out->memory) {
        const WGPUTextureDescriptor texture = {
            .label = { NULL, WGPU_STRLEN },
            .usage = usage,
            .dimension = WGPUTextureDimension_2D,
            .size = dma.size,
            .format = format,
            .mipLevelCount = 1,
            .sampleCount = 1,
            .viewFormatCount = view_count,
            .viewFormats = view_count ? views : NULL,
        };
        out->texture = create(out->memory, &texture);
    }
}

bool fotone_webgpu_swap_begin_native(WGPUProcSharedTextureMemoryBeginAccess begin,
    WGPUSharedTextureMemory memory, WGPUTexture texture)
{
    WGPUSharedTextureMemoryVkImageLayoutBeginState layout = {
        .chain.sType = WGPUSType_SharedTextureMemoryVkImageLayoutBeginState,
    };
    const WGPUSharedTextureMemoryBeginAccessDescriptor desc = {
        .nextInChain = &layout.chain,
    };
    return begin(memory, texture, &desc) == WGPUStatus_Success;
}

bool fotone_webgpu_swap_end_native(WGPUProcSharedTextureMemoryEndAccess end,
    WGPUProcSharedTextureMemoryEndAccessStateFreeMembers release,
    WGPUSharedTextureMemory memory, WGPUTexture texture,
    void (*fence)(void *, WGPUSharedFence), void *context)
{
    WGPUSharedTextureMemoryVkImageLayoutEndState layout = {
        .chain.sType = WGPUSType_SharedTextureMemoryVkImageLayoutEndState,
    };
    WGPUSharedTextureMemoryEndAccessState state = {
        .nextInChain = &layout.chain,
    };
    if (end(memory, texture, &state) != WGPUStatus_Success)
        return false;
    if (state.fenceCount)
        fence(context, state.fences[state.fenceCount - 1]);
    release(state);
    return true;
}

int32_t fotone_webgpu_fence_native(WGPUProcSharedFenceExportInfo export,
    WGPUSharedFence fence)
{
    WGPUSharedFenceSyncFDExportInfo sync = {
        .chain.sType = WGPUSType_SharedFenceSyncFDExportInfo,
        .handle = -1,
    };
    WGPUSharedFenceExportInfo info = { .nextInChain = &sync.chain };
    export(fence, &info);
    return info.type == WGPUSharedFenceType_SyncFD ? sync.handle : -1;
}

void fotone_webgpu_swap_work_done(void *request);

static void queue_done(WGPUQueueWorkDoneStatus status, WGPUStringView message,
    void *request, void *unused)
{
    (void)status;
    (void)message;
    (void)unused;
    fotone_webgpu_swap_work_done(request);
}

void fotone_webgpu_swap_queue_notify(WGPUProcQueueOnSubmittedWorkDone notify,
    WGPUQueue queue, void *request)
{
    const WGPUQueueWorkDoneCallbackInfo cb = {
        .mode = WGPUCallbackMode_AllowSpontaneous,
        .callback = queue_done,
        .userdata1 = request,
    };
    (void)notify(queue, cb);
}
