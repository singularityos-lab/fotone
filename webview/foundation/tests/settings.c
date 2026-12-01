#include <stdbool.h>
#include <stddef.h>
#include <string.h>

static size_t settings_called;
static bool mismatch;

void fotone_settings_default_environment(const char *key, const char *value)
{
    static const char *const keys[] = {
        "JSC_thresholdForJITAfterWarmUp",
        "JSC_thresholdForOptimizeAfterWarmUp",
        "JSC_thresholdForFTLOptimizeAfterWarmUp",
    };
    static const char *const values[] = { "250", "500", "50000" };
    const size_t index = settings_called++;
    if (index >= sizeof(keys) / sizeof(*keys)
        || strcmp(key, keys[index]) || strcmp(value, values[index]))
        mismatch = true;
}

bool fotone_settings_test_defaults(void)
{
    return settings_called == 3 && !mismatch;
}
