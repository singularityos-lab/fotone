#include <gio/gio.h>
#include <stdbool.h>
#include <stdint.h>
#include <string.h>

extern int32_t fotone_webview_permission_decision(const char *, uint8_t, uint8_t);
extern void fotone_webview_store_permission(const char *, uint8_t, bool);

static int32_t camera, microphone;
static unsigned reads, writes;
static bool bus_available = true;
static const char app_id[] = "org.fotone.Fixture";
static const char service[] = "org.freedesktop.impl.portal.PermissionStore";
static const char object_path[] = "/org/freedesktop/impl/portal/PermissionStore";
static const char *table_out, *id_out, *value_out;
static bool timestamp_out;

GDBusConnection *g_bus_get_sync(GBusType bus_type, GCancellable *cancel, GError **error)
{
    g_assert_cmpint(bus_type, ==, G_BUS_TYPE_SESSION);
    g_assert_null(cancel);
    g_assert_null(error);
    return bus_available ? (GDBusConnection *) g_object_new(G_TYPE_OBJECT, NULL) : NULL;
}

GVariant *g_dbus_connection_call_sync(GDBusConnection *connection, const gchar *name,
    const gchar *path, const gchar *interface, const gchar *method, GVariant *parameters,
    const GVariantType *reply_type, GDBusCallFlags flags, gint timeout,
    GCancellable *cancel, GError **error)
{
    g_assert_true(G_IS_OBJECT(connection));
    g_assert_cmpstr(name, ==, service);
    g_assert_cmpstr(path, ==, object_path);
    g_assert_cmpstr(interface, ==, service);
    g_assert_cmpstr(method, ==, "Lookup");
    g_assert_true(g_variant_type_equal(reply_type, G_VARIANT_TYPE("(a{sas}v)")));
    g_assert_cmpint(flags, ==, G_DBUS_CALL_FLAGS_NONE);
    g_assert_cmpint(timeout, ==, 500);
    g_assert_null(cancel);
    g_assert_null(error);
    const char *table, *id;
    g_variant_get(parameters, "(&s&s)", &table, &id);
    ++reads;
    GVariantBuilder entries;
    g_variant_builder_init(&entries, G_VARIANT_TYPE("a{sas}"));
    if (!strcmp(table, "devices")) {
        int32_t decision = !strcmp(id, "camera") ? camera : microphone;
        const char *values[] = { decision < 0 ? "ask" : decision ? "yes" : "no", "ignored", NULL };
        g_variant_builder_add(&entries, "{s^as}", app_id, values);
    } else {
        const char *empty[] = { NULL };
        g_variant_builder_add(&entries, "{s^as}", app_id, empty);
    }
    g_variant_unref(g_variant_ref_sink(parameters));
    return g_variant_ref_sink(g_variant_new("(a{sas}v)", &entries, g_variant_new_string("")));
}

extern void fotone_translate_test_request(GDBusConnection *, const gchar *,
    const gchar *, GVariant *, const GVariantType *, gint, GAsyncReadyCallback,
    gpointer);

void g_dbus_connection_call(GDBusConnection *connection, const gchar *name,
    const gchar *path, const gchar *interface, const gchar *method, GVariant *parameters,
    const GVariantType *reply_type, GDBusCallFlags flags, gint timeout,
    GCancellable *cancel, GAsyncReadyCallback callback, gpointer data)
{
    g_assert_true(G_IS_OBJECT(connection));
    if (!strcmp(interface, "dev.sinty.TranslateService")) {
        g_assert_cmpstr(method, ==, "Translate");
        g_assert_cmpint(flags, ==, G_DBUS_CALL_FLAGS_NONE);
        g_assert_null(cancel);
        fotone_translate_test_request(connection, name, path, parameters,
            reply_type, timeout, callback, data);
        return;
    }
    g_assert_cmpstr(name, ==, service);
    g_assert_cmpstr(path, ==, object_path);
    g_assert_cmpstr(interface, ==, service);
    g_assert_cmpstr(method, ==, "SetPermission");
    g_assert_null(reply_type);
    g_assert_cmpint(flags, ==, G_DBUS_CALL_FLAGS_NONE);
    g_assert_cmpint(timeout, ==, -1);
    g_assert_null(cancel);
    g_assert_null(callback);
    g_assert_null(data);
    const char *table, *id, *app;
    const char **values;
    gboolean create;
    g_variant_get(parameters, "(&sb&s&s^a&s)", &table, &create, &id, &app, &values);
    g_assert_true(create);
    g_assert_cmpstr(table, ==, table_out);
    g_assert_cmpstr(id, ==, id_out);
    g_assert_cmpstr(app, ==, app_id);
    g_assert_cmpstr(values[0], ==, value_out);
    if (timestamp_out) {
        char *end;
        int64_t stamp = g_ascii_strtoll(values[1], &end, 10);
        int64_t now = g_get_real_time() / G_USEC_PER_SEC;
        g_assert_cmpint(stamp, >=, now - 1);
        g_assert_cmpint(stamp, <=, now);
        g_assert_cmpstr(end, ==, "");
        g_assert_null(values[2]);
    } else {
        g_assert_null(values[1]);
    }
    ++writes;
    g_free(values);
    g_variant_unref(g_variant_ref_sink(parameters));
}

static bool stored(uint8_t kind, bool allow, const char *table, const char *id,
    const char *value, bool timestamp)
{
    unsigned prior = writes;
    table_out = table;
    id_out = id;
    value_out = value;
    timestamp_out = timestamp;
    fotone_webview_store_permission(app_id, kind, allow);
    return writes == prior + 1;
}

bool fotone_permission_test_policy(void)
{
    reads = 0;
    writes = 0;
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

    if (fotone_webview_permission_decision(app_id, 3, 0) != -1 ||
        fotone_webview_permission_decision("org.fotone.Missing", 1, 0) != -1)
        return false;
    bus_available = false;
    bool no_bus = fotone_webview_permission_decision(app_id, 1, 0) == -1;
    fotone_webview_store_permission(app_id, 1, true);
    bus_available = true;
    if (!no_bus || writes != 0)
        return false;

    return stored(1, false, "devices", "camera", "no", false)
        && stored(2, true, "devices", "microphone", "yes", false)
        && stored(3, true, "location", "location", "EXACT", true)
        && stored(3, false, "location", "location", "NONE", true)
        && stored(4, true, "notifications", "notification", "yes", false);
}
