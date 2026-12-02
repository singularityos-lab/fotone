#include <stdbool.h>
#include <stdint.h>
#include <string.h>

extern int32_t fotone_webview_permission_decision(const char *, uint8_t, uint8_t);
extern void fotone_webview_store_permission(const char *, uint8_t, bool);

static int32_t camera, microphone;
static unsigned reads;
static const char app_id[] = "org.fotone.Fixture";
static const char *table_out, *id_out, *app_out, *value_out;
static bool timestamp_out;

int32_t fotone_portal_permission_lookup(const char *table, const char *id, const char *app)
{
    ++reads;
    if (strcmp(table, "devices") || strcmp(app, app_id))
        return 2;
    if (!strcmp(id, "camera"))
        return camera;
    if (!strcmp(id, "microphone"))
        return microphone;
    return 2;
}

void fotone_portal_permission_store(const char *table, const char *id, const char *app,
    const char *value, bool timestamp)
{
    table_out = table;
    id_out = id;
    app_out = app;
    value_out = value;
    timestamp_out = timestamp;
}

static bool stored(const char *table, const char *id, const char *value, bool timestamp)
{
    return table_out && id_out && app_out && value_out
        && !strcmp(table_out, table) && !strcmp(id_out, id)
        && !strcmp(app_out, app_id) && !strcmp(value_out, value)
        && timestamp_out == timestamp;
}

bool fotone_permission_test_policy(void)
{
    reads = 0;
    if (fotone_webview_permission_decision(app_id, 0, 0) != -1 || reads != 0)
        return false;
    camera = 0;
    microphone = 1;
    if (fotone_webview_permission_decision(app_id, 1, 2) != 0 || reads != 1)
        return false;

    for (camera = -1; camera <= 1; ++camera) {
        for (microphone = -1; microphone <= 1; ++microphone) {
            const int32_t expected = camera == 0 || microphone == 0 ? 0
                : camera == 1 && microphone == 1 ? 1 : -1;
            if (fotone_webview_permission_decision(app_id, 1, 2) != expected)
                return false;
        }
    }

    fotone_webview_store_permission(app_id, 1, false);
    if (!stored("devices", "camera", "no", false))
        return false;
    fotone_webview_store_permission(app_id, 2, true);
    if (!stored("devices", "microphone", "yes", false))
        return false;
    fotone_webview_store_permission(app_id, 3, true);
    if (!stored("location", "location", "EXACT", true))
        return false;
    fotone_webview_store_permission(app_id, 3, false);
    if (!stored("location", "location", "NONE", true))
        return false;
    fotone_webview_store_permission(app_id, 4, true);
    return stored("notifications", "notification", "yes", false);
}
