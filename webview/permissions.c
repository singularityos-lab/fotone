#include "permissions.h"

#include <gio/gio.h>

typedef struct fdn_string {
    const char *data;
    size_t length;
    uint8_t owned;
} fdn_string;

extern int32_t fotone_webview_permission_value(const fdn_string *);

static const char bus[] = "org.freedesktop.impl.portal.PermissionStore";
static const char path[] = "/org/freedesktop/impl/portal/PermissionStore";

const uint8_t *fotone_permission_app(void *web)
{
    return web ? g_object_get_data(G_OBJECT(web), FOTONE_PERMISSION_APP_KEY) : NULL;
}

static int32_t permission_value(GVariant *perms, const char *app)
{
    GVariant *list = NULL;
    if (!g_variant_lookup(perms, app, "@as", &list))
        return -1;

    int32_t allowed = -1;
    if (g_variant_n_children(list)) {
        GVariant *first = g_variant_get_child_value(list, 0);
        fdn_string value = { 0 };
        value.data = g_variant_get_string(first, &value.length);
        allowed = fotone_webview_permission_value(&value);
        g_variant_unref(first);
    }
    g_variant_unref(list);
    return allowed;
}

int32_t fotone_portal_permission_lookup(const uint8_t *table, const uint8_t *id, const uint8_t *app)
{
    GDBusConnection *conn = g_bus_get_sync(G_BUS_TYPE_SESSION, NULL, NULL);
    if (!conn)
        return -1;

    GVariant *reply = g_dbus_connection_call_sync(conn, bus, path, bus, "Lookup",
        g_variant_new("(ss)", table, id), G_VARIANT_TYPE("(a{sas}v)"),
        G_DBUS_CALL_FLAGS_NONE, 500, NULL, NULL);
    g_object_unref(conn);
    if (!reply)
        return -1;

    GVariant *perms = g_variant_get_child_value(reply, 0);
    int32_t allowed = permission_value(perms, (const char *) app);
    g_variant_unref(perms);
    g_variant_unref(reply);
    return allowed;
}

void fotone_portal_permission_store(const uint8_t *table, const uint8_t *id,
    const uint8_t *app, const uint8_t *value, bool timestamp)
{
    GDBusConnection *conn = g_bus_get_sync(G_BUS_TYPE_SESSION, NULL, NULL);
    if (!conn)
        return;

    GVariantBuilder list;
    g_variant_builder_init(&list, G_VARIANT_TYPE("as"));
    g_variant_builder_add(&list, "s", value);
    if (timestamp) {
        char *stamp = g_strdup_printf("%" G_GINT64_FORMAT, g_get_real_time() / G_USEC_PER_SEC);
        g_variant_builder_add(&list, "s", stamp);
        g_free(stamp);
    }
    g_dbus_connection_call(conn, bus, path, bus, "SetPermission",
        g_variant_new("(sbssas)", table, TRUE, id, app, &list),
        NULL, G_DBUS_CALL_FLAGS_NONE, -1, NULL, NULL, NULL);
    g_object_unref(conn);
}
