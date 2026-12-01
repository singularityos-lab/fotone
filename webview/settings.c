#include "settings.h"

#include <gtk/gtk.h>
#include <string.h>

typedef struct {
    const char *data;
    size_t length;
    uint8_t owned;
} fdn_string;

typedef struct {
    int32_t prefer_dark, dark_scheme, animations, antialias, dpi, blink, blink_time;
    int32_t click_time, click_distance, drag_threshold, overlay;
} GtkPreferences;

extern void fotone_webview_normalize_settings(GtkPreferences *, FotonePreferences *,
    const fdn_string *, const fdn_string *);
extern bool fotone_webview_enable_feature(const fdn_string *);

static const char *const watched[] = {
    "gtk-font-name",
    "gtk-application-prefer-dark-theme",
    "gtk-interface-color-scheme",
    "gtk-enable-animations",
    "gtk-xft-antialias",
    "gtk-xft-hintstyle",
    "gtk-xft-rgba",
    "gtk-xft-dpi",
    "gtk-cursor-blink",
    "gtk-cursor-blink-time",
    "gtk-double-click-time",
    "gtk-double-click-distance",
    "gtk-dnd-drag-threshold",
    "gtk-overlay-scrolling",
};

static fdn_string string(const char *text)
{
    return text ? (fdn_string){ .data = text, .length = strlen(text) }
        : (fdn_string){ .data = "" };
}

static bool has(void *settings, const char *name)
{
    return g_object_class_find_property(G_OBJECT_GET_CLASS(settings), name) != NULL;
}

char *fotone_gtk_read_settings(void *settings, FotonePreferences *out)
{
    GtkPreferences input = { 0 };
    char *font = NULL, *hint = NULL, *rgba = NULL;
    g_object_get(settings,
        "gtk-font-name", &font,
        "gtk-application-prefer-dark-theme", &input.prefer_dark,
        "gtk-enable-animations", &input.animations,
        "gtk-xft-antialias", &input.antialias,
        "gtk-xft-hintstyle", &hint,
        "gtk-xft-rgba", &rgba,
        "gtk-xft-dpi", &input.dpi,
        "gtk-cursor-blink", &input.blink,
        "gtk-cursor-blink-time", &input.blink_time,
        "gtk-double-click-time", &input.click_time,
        "gtk-double-click-distance", &input.click_distance,
        "gtk-dnd-drag-threshold", &input.drag_threshold,
        "gtk-overlay-scrolling", &input.overlay,
        NULL);
#if GTK_CHECK_VERSION(4, 20, 0)
    if (has(settings, "gtk-interface-color-scheme")) {
        int32_t scheme = 0;
        g_object_get(settings, "gtk-interface-color-scheme", &scheme, NULL);
        input.dark_scheme = scheme == GTK_INTERFACE_COLOR_SCHEME_DARK;
    }
#endif
    const fdn_string hint_name = string(hint), layout_name = string(rgba);
    fotone_webview_normalize_settings(&input, out, &hint_name, &layout_name);
    g_free(rgba);
    g_free(hint);
    return font;
}

void fotone_gtk_follow_settings(void *settings, void *display, FotoneGtkSettingsChanged changed)
{
    for (size_t i = 0; i < G_N_ELEMENTS(watched); ++i) {
        if (has(settings, watched[i])) {
            char *signal = g_strconcat("notify::", watched[i], NULL);
            g_signal_connect_object(settings, signal, G_CALLBACK(changed), display, 0);
            g_free(signal);
        }
    }
}

bool fotone_gtk_enable_feature(const char *name)
{
    const fdn_string id = string(name);
    return fotone_webview_enable_feature(&id);
}

void fotone_settings_default_environment(const uint8_t *key, const uint8_t *value)
{
    g_setenv((const char *) key, (const char *) value, FALSE);
}
