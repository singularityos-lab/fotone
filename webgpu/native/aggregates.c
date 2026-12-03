#define WGPU_SKIP_DECLARATIONS 1
#include <dawn/webgpu.h>

void fotone_webgpu_buffer_map_ready(uint32_t status, void *request);

static void map_ready(WGPUMapAsyncStatus status, WGPUStringView message,
    void *request, void *unused)
{
    (void)message;
    (void)unused;
    fotone_webgpu_buffer_map_ready(status, request);
}

void fotone_webgpu_buffer_map_native(WGPUProcBufferMapAsync map, WGPUBuffer buffer,
    uint64_t mode, size_t size, void *request)
{
    WGPUBufferMapCallbackInfo callback = {
        .mode = WGPUCallbackMode_AllowSpontaneous,
        .callback = map_ready,
        .userdata1 = request,
    };
    (void)map(buffer, mode, 0, size, callback);
}

void fotone_webgpu_buffer_label_native(WGPUProcBufferSetLabel set,
    WGPUBuffer buffer, const char *label)
{
    set(buffer, (WGPUStringView){ label, WGPU_STRLEN });
}

void fotone_webgpu_buffer_inject_native(WGPUProcDeviceInjectError inject,
    WGPUDevice device, const char *message)
{
    inject(device, WGPUErrorType_Validation,
        (WGPUStringView){ message, WGPU_STRLEN });
}

typedef struct {
    uint8_t *data;
    size_t size;
} FotoneBufferBytes;

void fotone_webgpu_buffer_copy(void *, const FotoneBufferBytes *, size_t);
void fotone_webgpu_queue_write_buffer(void *, void *, uint64_t,
    const FotoneBufferBytes *);

void wgpuBufferCopy(void *buffer, FotoneBufferBytes bytes, size_t offset)
{
    fotone_webgpu_buffer_copy(buffer, &bytes, offset);
}

void wgpuQueueWriteBuffer(void *queue, void *buffer, uint64_t offset,
    FotoneBufferBytes bytes)
{
    fotone_webgpu_queue_write_buffer(queue, buffer, offset, &bytes);
}

void fotone_webgpu_queue_work_done(uint32_t status, void *request);

static void work_ready(WGPUQueueWorkDoneStatus status, WGPUStringView message,
    void *request, void *unused)
{
    (void)message;
    (void)unused;
    fotone_webgpu_queue_work_done(status, request);
}

void fotone_webgpu_queue_native_work(WGPUProcQueueOnSubmittedWorkDone work,
    WGPUQueue queue, void *request)
{
    const WGPUQueueWorkDoneCallbackInfo cb = {
        .mode = WGPUCallbackMode_AllowSpontaneous,
        .callback = work_ready,
        .userdata1 = request,
    };
    (void)work(queue, cb);
}

void fotone_webgpu_queue_write_texture(void *, const void *,
    const FotoneBufferBytes *, const void *, const void *);

void wgpuQueueWriteTexture(void *queue, const void *texture,
    FotoneBufferBytes bytes, const void *layout, const void *size)
{
    fotone_webgpu_queue_write_texture(queue, texture, &bytes, layout, size);
}

void fotone_webgpu_shader_info_ready(uint32_t, const WGPUCompilationInfo *, void *);

static void shader_info_ready(WGPUCompilationInfoRequestStatus status,
    const WGPUCompilationInfo *info, void *request, void *unused)
{
    (void)unused;
    fotone_webgpu_shader_info_ready(status, info, request);
}

void fotone_webgpu_shader_native_compile(WGPUProcShaderModuleGetCompilationInfo get,
    WGPUShaderModule shader, void *request)
{
    const WGPUCompilationInfoCallbackInfo cb = {
        .mode = WGPUCallbackMode_AllowSpontaneous,
        .callback = shader_info_ready,
        .userdata1 = request,
    };
    (void)get(shader, cb);
}

void fotone_webgpu_pipeline_ready(uint32_t, void *, const char *, size_t, void *);

static void compute_ready(WGPUCreatePipelineAsyncStatus status,
    WGPUComputePipeline pipeline, WGPUStringView result, void *request,
    void *unused)
{
    (void)unused;
    fotone_webgpu_pipeline_ready(status, pipeline, result.data,
        result.length, request);
}

void fotone_webgpu_compute_native_async(WGPUProcDeviceCreateComputePipelineAsync create,
    WGPUDevice device, const WGPUComputePipelineDescriptor *desc, void *request)
{
    const WGPUCreateComputePipelineAsyncCallbackInfo cb = {
        .mode = WGPUCallbackMode_AllowSpontaneous,
        .callback = compute_ready,
        .userdata1 = request,
    };
    (void)create(device, desc, cb);
}

static void render_ready(WGPUCreatePipelineAsyncStatus status,
    WGPURenderPipeline pipeline, WGPUStringView result, void *request,
    void *unused)
{
    (void)unused;
    fotone_webgpu_pipeline_ready(status, pipeline, result.data,
        result.length, request);
}

void fotone_webgpu_render_native_async(WGPUProcDeviceCreateRenderPipelineAsync create,
    WGPUDevice device, const WGPURenderPipelineDescriptor *desc, void *request)
{
    const WGPUCreateRenderPipelineAsyncCallbackInfo cb = {
        .mode = WGPUCallbackMode_AllowSpontaneous,
        .callback = render_ready,
        .userdata1 = request,
    };
    (void)create(device, desc, cb);
}

void fotone_webgpu_adapter_info_free(WGPUProcAdapterInfoFreeMembers release,
    const WGPUAdapterInfo *info)
{
    release(*info);
}

void fotone_webgpu_native_features_free(WGPUProcSupportedFeaturesFreeMembers release,
    const WGPUSupportedFeatures *features)
{
    release(*features);
}

void fotone_webgpu_adapter_ready(uint32_t, void *, const char *, size_t, void *);
void fotone_webgpu_device_ready(uint32_t, void *, const char *, size_t, void *);
void fotone_webgpu_native_device_lost(uint32_t, const char *, size_t, void *);
void fotone_webgpu_native_uncaptured_error(uint32_t, const char *, size_t, void *);
void fotone_webgpu_native_scope_popped(uint32_t, uint32_t, const char *, size_t,
    void *);

static void adapter_ready(WGPURequestAdapterStatus status, WGPUAdapter adapter,
    WGPUStringView result, void *request, void *unused)
{
    (void)unused;
    fotone_webgpu_adapter_ready(status, adapter, result.data, result.length,
        request);
}

void fotone_webgpu_native_request_adapter(WGPUProcInstanceRequestAdapter start,
    WGPUInstance instance, const WGPURequestAdapterOptions *options, void *request)
{
    const WGPURequestAdapterCallbackInfo cb = {
        .mode = WGPUCallbackMode_AllowSpontaneous,
        .callback = adapter_ready,
        .userdata1 = request,
    };
    (void)start(instance, options, cb);
}

static void device_ready(WGPURequestDeviceStatus status, WGPUDevice device,
    WGPUStringView result, void *request, void *unused)
{
    (void)unused;
    fotone_webgpu_device_ready(status, device, result.data, result.length,
        request);
}

static void device_lost(const WGPUDevice *native, WGPUDeviceLostReason reason,
    WGPUStringView message, void *device, void *unused)
{
    (void)native;
    (void)unused;
    fotone_webgpu_native_device_lost(reason, message.data, message.length, device);
}

static void uncaptured_error(const WGPUDevice *native, WGPUErrorType type,
    WGPUStringView message, void *device, void *unused)
{
    (void)native;
    (void)unused;
    fotone_webgpu_native_uncaptured_error(type, message.data, message.length,
        device);
}

void fotone_webgpu_native_request_device(WGPUProcAdapterRequestDevice start,
    WGPUAdapter adapter, WGPUDeviceDescriptor *desc, void *device, void *request)
{
    const WGPURequestDeviceCallbackInfo cb = {
        .mode = WGPUCallbackMode_AllowSpontaneous,
        .callback = device_ready,
        .userdata1 = request,
    };
    desc->deviceLostCallbackInfo.mode = WGPUCallbackMode_AllowSpontaneous;
    desc->deviceLostCallbackInfo.callback = device_lost;
    desc->deviceLostCallbackInfo.userdata1 = device;
    desc->uncapturedErrorCallbackInfo.callback = uncaptured_error;
    desc->uncapturedErrorCallbackInfo.userdata1 = device;
    (void)start(adapter, desc, cb);
}

static void scope_popped(WGPUPopErrorScopeStatus status, WGPUErrorType kind,
    WGPUStringView message, void *request, void *unused)
{
    (void)unused;
    fotone_webgpu_native_scope_popped(status, kind, message.data, message.length,
        request);
}

void fotone_webgpu_native_pop_scope(WGPUProcDevicePopErrorScope pop,
    WGPUDevice device, void *request)
{
    const WGPUPopErrorScopeCallbackInfo cb = {
        .mode = WGPUCallbackMode_AllowSpontaneous,
        .callback = scope_popped,
        .userdata1 = request,
    };
    (void)pop(device, cb);
}
