#include "services.h"

#include <stdint.h>
#include <stdio.h>
#include <string.h>

typedef struct {
    const char *data;
    size_t length;
    uint8_t owned;
} fdn_string;

typedef struct {
    char *path;
    GDir *dir;
} Directory;

extern bool fotone_webview_find_provider(const fdn_string *, FotoneProvider *);
extern bool fotone_webview_match_provider(const fdn_string *, const fdn_string *);
extern size_t fotone_webview_select_nearby(uintptr_t, size_t, uintptr_t, size_t);
extern bool fotone_webview_can_share_nearby(bool, bool);
extern const char *fotone_webview_nearby_name(const char *, const char *);

static const char nearby[] = "dev.sinty.Nearby";
static const char nearby_path[] = "/dev/sinty/Nearby";
static const char nearby_iface[] = "dev.sinty.Nearby1";

static fdn_string string(const char *text)
{
    return text ? (fdn_string){ .data = text, .length = strlen(text) }
        : (fdn_string){ .data = "" };
}

const char *fotone_services_user_data(void)
{
    return g_get_user_data_dir();
}

const char *fotone_services_system_data(size_t index)
{
    return g_get_system_data_dirs()[index];
}

uintptr_t fotone_services_open_directory(const char *base, const char *app, const char *group)
{
    char *path = g_build_filename(base, app, group, NULL);
    GDir *dir = g_dir_open(path, 0, NULL);
    if (!dir) {
        g_free(path);
        return 0;
    }
    Directory *handle = g_new(Directory, 1);
    *handle = (Directory){ .path = path, .dir = dir };
    return (uintptr_t) handle;
}

void fotone_services_close_directory(uintptr_t directory)
{
    Directory *handle = (Directory *) directory;
    g_dir_close(handle->dir);
    g_free(handle->path);
    g_free(handle);
}

bool fotone_services_next_entry(uintptr_t directory, fdn_string *out)
{
    const char *name = g_dir_read_name(((Directory *) directory)->dir);
    if (!name)
        return false;
    *out = string(name);
    return true;
}

bool fotone_services_read_provider(uintptr_t directory, const fdn_string *name,
    const fdn_string *expected, FotoneProvider *out)
{
    const Directory *handle = (const Directory *) directory;
    g_autofree char *path = g_build_filename(handle->path, name->data, NULL);
    g_autoptr(GKeyFile) file = g_key_file_new();
    if (!g_key_file_load_from_file(file, path, G_KEY_FILE_NONE, NULL))
        return false;

    const char group[] = "Capability";
    g_autofree char *interface = g_key_file_get_string(file, group, "Interface", NULL);
    if (!interface)
        return false;
    const fdn_string actual = string(interface);
    if (!fotone_webview_match_provider(&actual, expected))
        return false;

    g_autofree char *bus = g_key_file_get_string(file, group, "BusName", NULL);
    g_autofree char *object = g_key_file_get_string(file, group, "ObjectPath", NULL);
    if (!bus || !object || !g_dbus_is_name(bus) || !g_variant_is_object_path(object))
        return false;
    *out = (FotoneProvider){ .bus = g_steal_pointer(&bus), .path = g_steal_pointer(&object) };
    return true;
}

bool fotone_services_find(const char *interface, FotoneProvider *out)
{
    const fdn_string name = string(interface);
    return fotone_webview_find_provider(&name, out);
}

void fotone_services_free_provider(FotoneProvider *provider)
{
    g_free(provider->bus);
    g_free(provider->path);
}

bool fotone_services_available(const char *interface)
{
    FotoneProvider provider;
    if (!fotone_services_find(interface, &provider))
        return false;
    fotone_services_free_provider(&provider);
    return true;
}

static void called(GObject *source, GAsyncResult *result, gpointer data)
{
    (void) data;
    GVariant *reply = g_dbus_connection_call_finish(G_DBUS_CONNECTION(source), result, NULL);
    if (reply)
        g_variant_unref(reply);
}

void fotone_services_call(const char *interface, const char *method, GVariant *params)
{
    FotoneProvider provider;
    if (fotone_services_find(interface, &provider)) {
        GDBusConnection *conn = g_bus_get_sync(G_BUS_TYPE_SESSION, NULL, NULL);
        if (conn) {
            g_dbus_connection_call(conn, provider.bus, provider.path, interface, method, params,
                NULL, G_DBUS_CALL_FLAGS_NONE, 30000, NULL, called, NULL);
            g_object_unref(conn);
            fotone_services_free_provider(&provider);
            return;
        }
        fotone_services_free_provider(&provider);
    }
    if (params)
        g_variant_unref(g_variant_ref_sink(params));
}

bool fotone_services_add_device(uintptr_t list, size_t index, uintptr_t out, size_t slot)
{
    g_autoptr(GVariant) device = g_variant_get_child_value((GVariant *) list, index);
    gboolean paired = FALSE, reachable = FALSE;
    g_variant_lookup(device, "paired", "b", &paired);
    g_variant_lookup(device, "reachable", "b", &reachable);
    if (!fotone_webview_can_share_nearby(paired, reachable))
        return false;

    const char *id = NULL, *name = NULL;
    if (!g_variant_lookup(device, "id", "&s", &id))
        return false;
    g_variant_lookup(device, "name", "&s", &name);
    ((FotoneDevice *) out)[slot] = (FotoneDevice){
        .id = g_strdup(id),
        .name = g_strdup(fotone_webview_nearby_name(id, name)),
    };
    return true;
}

size_t fotone_services_nearby_devices(FotoneDevice *out, size_t capacity)
{
    g_autoptr(GDBusConnection) conn = g_bus_get_sync(G_BUS_TYPE_SESSION, NULL, NULL);
    if (!conn)
        return 0;

    g_autoptr(GVariant) reply = g_dbus_connection_call_sync(conn, nearby, nearby_path,
        nearby_iface, "ListDevices", NULL, G_VARIANT_TYPE("(aa{sv})"),
        G_DBUS_CALL_FLAGS_NO_AUTO_START, 250, NULL, NULL);
    if (!reply)
        return 0;

    g_autoptr(GVariant) list = g_variant_get_child_value(reply, 0);
    return fotone_webview_select_nearby((uintptr_t) list, g_variant_n_children(list),
        (uintptr_t) out, capacity);
}

void fotone_services_free_devices(FotoneDevice *devices, size_t count)
{
    for (size_t i = 0; i < count; ++i) {
        g_free(devices[i].id);
        g_free(devices[i].name);
    }
}

static void shared(GObject *source, GAsyncResult *result, gpointer data)
{
    (void) data;
    g_autoptr(GError) error = NULL;
    g_autoptr(GVariant) reply = g_dbus_connection_call_finish(G_DBUS_CONNECTION(source), result,
        &error);
    if (!reply)
        fprintf(stderr, "warning: fotone nearby: %s\n", error ? error->message : "share failed");
}

void fotone_services_share_url(const char *id, const char *url)
{
    g_autoptr(GDBusConnection) conn = g_bus_get_sync(G_BUS_TYPE_SESSION, NULL, NULL);
    if (conn)
        g_dbus_connection_call(conn, nearby, nearby_path, nearby_iface, "ShareUrl",
            g_variant_new("(ss)", id, url), NULL, G_DBUS_CALL_FLAGS_NONE, -1, NULL, shared, NULL);
}
