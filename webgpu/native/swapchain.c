#define WGPU_SKIP_DECLARATIONS 1
#include <dawn/webgpu.h>

void fotone_webgpu_swap_free_end(
    WGPUProcSharedTextureMemoryEndAccessStateFreeMembers release,
    const WGPUSharedTextureMemoryEndAccessState *state)
{
    release(*state);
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
