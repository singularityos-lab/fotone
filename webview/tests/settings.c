#define _POSIX_C_SOURCE 200809L

#include <stdbool.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>

static size_t settings_called;
static bool mismatch;

int g_setenv(const char *key, const char *value, int overwrite)
{
    static const char *const keys[] = {
        "JSC_thresholdForJITAfterWarmUp",
        "JSC_thresholdForOptimizeAfterWarmUp",
        "JSC_thresholdForFTLOptimizeAfterWarmUp",
    };
    static const char *const values[] = { "250", "500", "50000" };
    if (!strcmp(key, "PIPEWIRE_PROPS") || !strcmp(key, "PULSE_PROP"))
        return setenv(key, value, overwrite) == 0;
    const size_t index = settings_called++;
    if (overwrite || index >= sizeof(keys) / sizeof(*keys)
        || strcmp(key, keys[index]) || strcmp(value, values[index]))
        mismatch = true;
    return 1;
}

bool fotone_settings_test_defaults(void)
{
    return settings_called == 3 && !mismatch;
}
