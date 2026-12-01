#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>
#include <dlfcn.h>
#include <gtk/gtk.h>

typedef struct fdn_string {
    const char *data;
    size_t length;
    uint8_t owned;
} fdn_string;

extern bool fotone_webview_apply_material(size_t, const fdn_string *);

static fdn_string string(const char *text)
{
    return (fdn_string){ .data = text, .length = strlen(text) };
}

fdn_string fotone_desktop_span(const fdn_string *value, uint64_t start, uint64_t end)
{
    if (start >= end || end > value->length)
        return (fdn_string){ .data = "" };
    return (fdn_string){ .data = value->data + start, .length = end - start };
}

bool fotone_desktop_audio_names(fdn_string *name, fdn_string *id)
{
    if (g_getenv("PIPEWIRE_PROPS") || g_getenv("PULSE_PROP"))
        return false;
    GApplication *app = g_application_get_default();
    const char *program = g_get_prgname();
    const char *app_name = g_get_application_name();
    const char *app_id = app ? g_application_get_application_id(app) : NULL;
    if (!app_name)
        app_name = program;
    if (!app_name)
        return false;
    *name = string(app_name);
    *id = string(app_id ? app_id : (program ? program : app_name));
    return true;
}

void fotone_desktop_audio_env(const fdn_string *pipewire, const fdn_string *pulse)
{
    char *pw = g_strndup(pipewire->data, pipewire->length);
    char *pa = g_strndup(pulse->data, pulse->length);
    g_setenv("PIPEWIRE_PROPS", pw, FALSE);
    g_setenv("PULSE_PROP", pa, FALSE);
    g_free(pa);
    g_free(pw);
}

typedef gboolean (*Frame)(GtkWidget *, GtkWidget *, uint32_t, uint32_t);

static Frame frame(void)
{
    static bool looked;
    static Frame effect;
    if (!looked) {
        looked = true;
        void *handle = dlopen("libsingularity.so.0", RTLD_LAZY);
        if (handle)
            effect = (Frame)dlsym(handle, "singularity_surface_effect_set_frame");
    }
    return effect;
}

static void style(GtkWidget *win)
{
    static bool styled;
    if (styled)
        return;
    styled = true;
    GtkCssProvider *provider = gtk_css_provider_new();
    gtk_css_provider_load_from_string(provider, "window.fotone-material { background: none; }");
    gtk_style_context_add_provider_for_display(gtk_widget_get_display(win),
        GTK_STYLE_PROVIDER(provider), GTK_STYLE_PROVIDER_PRIORITY_APPLICATION);
    g_object_unref(provider);
}

bool fotone_desktop_set_frame(size_t widget, uint32_t mode, uint32_t strength)
{
    GtkWidget *view = (GtkWidget *)widget;
    Frame effect = frame();
    if (!effect)
        return false;
    GtkRoot *root = gtk_widget_get_root(view);
    if (!root)
        return false;
    GtkWidget *win = GTK_WIDGET(root);
    if (!effect(win, view, mode, strength))
        return false;
    style(win);
    gtk_widget_add_css_class(win, "fotone-material");
    return true;
}

bool fotone_desktop_apply_material(GtkWidget *widget, const char *text)
{
    const fdn_string input = string(text);
    return fotone_webview_apply_material((size_t)widget, &input);
}
