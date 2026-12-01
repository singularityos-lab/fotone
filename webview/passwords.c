#define _DEFAULT_SOURCE

#include "passwords.h"

#include <gtk/gtk.h>
#include <libsecret/secret.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <wpe/webkit.h>

typedef struct {
    const char *data;
    size_t length;
    uint8_t owned;
} fdn_string;

typedef struct {
    size_t user, password;
} PasswordFields;

typedef struct {
    GPtrArray *names, *values;
} Fields;

typedef struct {
    char *host, *user, *password;
    GtkWindow *parent;
} Save;

typedef struct {
    WebKitWebView *web;
    char *host, *page, *user;
} Fill;

extern bool fotone_webview_password_origin(const fdn_string *, const fdn_string *);
extern bool fotone_webview_pick_password_fields(uintptr_t, size_t, PasswordFields *);

static const SecretSchema schema = {
    .name = "dev.sinty.fotone.Password",
    .flags = SECRET_SCHEMA_NONE,
    .attributes = {
        { "host", SECRET_SCHEMA_ATTRIBUTE_STRING },
        { "username", SECRET_SCHEMA_ATTRIBUTE_STRING },
    },
};

static const char world[] = "fotone-passwords";
static const char probe[] = "return !!document.querySelector('input[type=password]');";
static const char fill_script[] =
    "if (new URL(page).origin !== location.origin) return false;\n"
    "var pw = document.querySelector('input[type=password]');\n"
    "if (!pw || pw.value) return false;\n"
    "var scope = pw.form || document;\n"
    "var fields = scope.querySelectorAll('input[type=text], input[type=email], input:not([type])');\n"
    "var user = null;\n"
    "for (var i = 0; i < fields.length; i++) if (fields[i].compareDocumentPosition(pw) & 4) user = fields[i];\n"
    "function set(e, v) { e.value = v; e.dispatchEvent(new Event('input', { bubbles: true })); e.dispatchEvent(new Event('change', { bubbles: true })); }\n"
    "if (user && !user.value) set(user, u);\n"
    "set(pw, p);\n"
    "return true;";

static fdn_string string(const char *text)
{
    return text ? (fdn_string){ .data = text, .length = strlen(text) }
        : (fdn_string){ .data = "" };
}

static char *host_of(const char *uri, char **origin)
{
    if (!uri)
        return NULL;
    g_autoptr(GUri) parsed = g_uri_parse(uri, G_URI_FLAGS_NONE, NULL);
    if (!parsed)
        return NULL;
    const fdn_string protocol = string(g_uri_get_scheme(parsed));
    const fdn_string host = string(g_uri_get_host(parsed));
    if (!fotone_webview_password_origin(&protocol, &host))
        return NULL;
    if (origin)
        *origin = g_uri_join(G_URI_FLAGS_NONE, protocol.data, NULL, host.data,
            g_uri_get_port(parsed), "/", NULL, NULL);
    return g_strdup(host.data);
}

fdn_string fotone_password_field_name(uintptr_t handle, size_t index)
{
    Fields *fields = (Fields *) handle;
    return string(g_ptr_array_index(fields->names, index));
}

bool fotone_password_field_has_value(uintptr_t handle, size_t index)
{
    Fields *fields = (Fields *) handle;
    const char *value = g_ptr_array_index(fields->values, index);
    return value && value[0];
}

static void save_free(Save *save)
{
    g_clear_object(&save->parent);
    g_free(save->host);
    g_free(save->user);
    explicit_bzero(save->password, strlen(save->password));
    g_free(save->password);
    g_free(save);
}

static void stored(GObject *source, GAsyncResult *result, gpointer data)
{
    (void) source;
    (void) data;
    g_autoptr(GError) error = NULL;
    if (!secret_password_store_finish(result, &error))
        fprintf(stderr, "warning: fotone passwords: %s\n", error ? error->message : "cannot store");
}

static void save_chosen(GObject *source, GAsyncResult *result, gpointer data)
{
    Save *save = data;
    if (gtk_alert_dialog_choose_finish(GTK_ALERT_DIALOG(source), result, NULL) == 1) {
        g_autofree char *label = g_strdup_printf("%s (%s)", save->host, save->user);
        secret_password_store(&schema, SECRET_COLLECTION_DEFAULT, label, save->password,
            NULL, stored, NULL, "host", save->host, "username", save->user, NULL);
    }
    save_free(save);
}

static void known(GObject *source, GAsyncResult *result, gpointer data)
{
    (void) source;
    Save *save = data;
    char *existing = secret_password_lookup_finish(result, NULL);
    bool same = existing && !strcmp(existing, save->password);
    if (existing)
        secret_password_free(existing);
    if (same) {
        save_free(save);
        return;
    }

    g_autofree char *message = g_strdup_printf(
        g_dgettext("fotone", "Save the password for %s on %s?"), save->user, save->host);
    g_autoptr(GtkAlertDialog) dialog = gtk_alert_dialog_new("%s", message);
    const char *labels[] = { g_dgettext("fotone", "_Not Now"), g_dgettext("fotone", "_Save"), NULL };
    gtk_alert_dialog_set_buttons(dialog, labels);
    gtk_alert_dialog_set_cancel_button(dialog, 0);
    gtk_alert_dialog_set_default_button(dialog, 1);
    gtk_alert_dialog_choose(dialog, save->parent, NULL, save_chosen, save);
}

void fotone_password_submit(void *view, void *request, void *parent)
{
    WebKitWebView *web = WEBKIT_WEB_VIEW(view);
    g_autofree char *host = host_of(webkit_web_view_get_uri(web), NULL);
    if (!host)
        return;

    Fields fields = { 0 };
    if (!webkit_form_submission_request_list_text_fields(request, &fields.names, &fields.values)
        || !fields.names || !fields.values)
        return;
    const size_t count = MIN(MIN(fields.names->len, fields.values->len), 64u);
    PasswordFields chosen;
    if (!fotone_webview_pick_password_fields((uintptr_t) &fields, count, &chosen))
        return;

    Save *save = g_new0(Save, 1);
    save->host = g_steal_pointer(&host);
    save->user = g_strdup(g_ptr_array_index(fields.values, chosen.user));
    save->password = g_strdup(g_ptr_array_index(fields.values, chosen.password));
    save->parent = parent ? g_object_ref(parent) : NULL;
    secret_password_lookup(&schema, NULL, known, save, "host", save->host,
        "username", save->user, NULL);
}

static void fill_free(Fill *fill)
{
    g_object_unref(fill->web);
    g_free(fill->host);
    g_free(fill->page);
    g_free(fill->user);
    g_free(fill);
}

static void filled(GObject *source, GAsyncResult *result, gpointer data)
{
    (void) data;
    g_autoptr(JSCValue) value =
        webkit_web_view_call_async_javascript_function_finish(WEBKIT_WEB_VIEW(source), result, NULL);
}

static void got_password(GObject *source, GAsyncResult *result, gpointer data)
{
    (void) source;
    Fill *fill = data;
    char *password = secret_password_lookup_finish(result, NULL);
    if (password) {
        g_autofree char *host = host_of(webkit_web_view_get_uri(fill->web), NULL);
        if (host && !strcmp(host, fill->host)) {
            GVariantBuilder args;
            g_variant_builder_init(&args, G_VARIANT_TYPE("a{sv}"));
            g_variant_builder_add(&args, "{sv}", "u", g_variant_new_string(fill->user));
            g_variant_builder_add(&args, "{sv}", "p", g_variant_new_string(password));
            g_variant_builder_add(&args, "{sv}", "page", g_variant_new_string(fill->page));
            webkit_web_view_call_async_javascript_function(fill->web, fill_script, -1,
                g_variant_builder_end(&args), world, NULL, NULL, filled, NULL);
        }
        secret_password_free(password);
    }
    fill_free(fill);
}

static void found(GObject *source, GAsyncResult *result, gpointer data)
{
    (void) source;
    Fill *fill = data;
    GList *items = secret_password_search_finish(result, NULL);
    if (!items) {
        fill_free(fill);
        return;
    }

    GHashTable *attrs = secret_retrievable_get_attributes(items->data);
    const char *user = g_hash_table_lookup(attrs, "username");
    fill->user = g_strdup(user);
    g_hash_table_unref(attrs);
    g_list_free_full(items, g_object_unref);
    if (!fill->user) {
        fill_free(fill);
        return;
    }

    secret_password_lookup(&schema, NULL, got_password, fill,
        "host", fill->host, "username", fill->user, NULL);
}

static void probed(GObject *source, GAsyncResult *result, gpointer data)
{
    Fill *fill = data;
    g_autoptr(JSCValue) value =
        webkit_web_view_call_async_javascript_function_finish(WEBKIT_WEB_VIEW(source), result, NULL);
    if (!value || !jsc_value_to_boolean(value)) {
        fill_free(fill);
        return;
    }
    secret_password_search(&schema, SECRET_SEARCH_NONE, NULL, found, fill,
        "host", fill->host, NULL);
}

void fotone_password_fill(void *view)
{
    WebKitWebView *web = WEBKIT_WEB_VIEW(view);
    char *page = NULL;
    char *host = host_of(webkit_web_view_get_uri(web), &page);
    if (!host)
        return;

    Fill *fill = g_new0(Fill, 1);
    fill->web = g_object_ref(web);
    fill->host = host;
    fill->page = page;
    webkit_web_view_call_async_javascript_function(web, probe, -1, NULL, world,
        NULL, NULL, probed, fill);
}
