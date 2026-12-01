#include "accent.h"

#include <gio/gio.h>
#include <stdbool.h>
#include <stdint.h>

extern bool fotone_webview_accent_hex(double, double, double, uint8_t *);

static const char portal[] = "org.freedesktop.portal.Desktop";
static const char path[] = "/org/freedesktop/portal/desktop";
static const char iface[] = "org.freedesktop.portal.Settings";
static const char namespace[] = "org.freedesktop.appearance";
static const char key[] = "accent-color";

typedef struct {
    GWeakRef display;
    FotoneAccentSet set;
} AccentTarget;

typedef struct {
    GDBusConnection *bus;
    guint subscription;
} AccentWatch;

static void apply(AccentTarget *target, GVariant *value)
{
    if (!value)
        return;

    GVariant *v = g_variant_ref(value);
    while (g_variant_is_of_type(v, G_VARIANT_TYPE_VARIANT)) {
        GVariant *inner = g_variant_get_variant(v);
        g_variant_unref(v);
        v = inner;
    }
    if (g_variant_is_of_type(v, G_VARIANT_TYPE("(ddd)"))) {
        double r, g, b;
        uint8_t out[8];
        g_variant_get(v, "(ddd)", &r, &g, &b);
        const char *color = fotone_webview_accent_hex(r, g, b, out) ? (const char *) out : "";
        GObject *display = g_weak_ref_get(&target->display);
        if (display) {
            target->set(display, color);
            g_object_unref(display);
        }
    }
    g_variant_unref(v);
}

static void changed(GDBusConnection *bus, const char *sender, const char *object,
    const char *interface, const char *signal, GVariant *params, gpointer data)
{
    (void) bus;
    (void) sender;
    (void) object;
    (void) interface;
    (void) signal;
    if (!g_variant_is_of_type(params, G_VARIANT_TYPE("(ssv)")))
        return;

    const char *ns, *name;
    GVariant *value;
    g_variant_get(params, "(&s&sv)", &ns, &name, &value);
    if (!g_strcmp0(ns, namespace) && !g_strcmp0(name, key))
        apply(data, value);
    g_variant_unref(value);
}

static void target_free(gpointer data)
{
    AccentTarget *target = data;
    g_weak_ref_clear(&target->display);
    g_free(target);
}

static void watch_free(gpointer data)
{
    AccentWatch *watch = data;
    g_dbus_connection_signal_unsubscribe(watch->bus, watch->subscription);
    g_object_unref(watch->bus);
    g_free(watch);
}

void fotone_portal_accent_follow(void *display, FotoneAccentSet set)
{
    GDBusConnection *bus = g_bus_get_sync(G_BUS_TYPE_SESSION, NULL, NULL);
    if (!bus)
        return;

    AccentTarget *target = g_new(AccentTarget, 1);
    g_weak_ref_init(&target->display, display);
    target->set = set;
    GVariant *reply = g_dbus_connection_call_sync(bus, portal, path, iface, "ReadOne",
        g_variant_new("(ss)", namespace, key), G_VARIANT_TYPE("(v)"),
        G_DBUS_CALL_FLAGS_NONE, 2000, NULL, NULL);
    if (reply) {
        GVariant *value;
        g_variant_get(reply, "(v)", &value);
        apply(target, value);
        g_variant_unref(value);
        g_variant_unref(reply);
    }

    AccentWatch *watch = g_new(AccentWatch, 1);
    watch->bus = bus;
    watch->subscription = g_dbus_connection_signal_subscribe(bus, portal, iface,
        "SettingChanged", path, NULL, G_DBUS_SIGNAL_FLAGS_NONE, changed, target, target_free);
    g_object_set_data_full(display, "fotone-accent-watch", watch, watch_free);
}
