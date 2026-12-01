#include "translate.h"
#include "services.h"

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
    uint64_t next, end, single_until;
} Translation;

typedef struct {
    WebKitWebView *web;
    FotoneProvider provider;
    GDBusConnection *conn;
    GPtrArray *texts;
    Translation state;
} Job;

extern bool fotone_webview_load_translation(uintptr_t, const fdn_string *);
extern void fotone_webview_translate_next(uintptr_t, Translation *);
extern void fotone_webview_translated(uintptr_t, Translation *, const fdn_string *, bool);

static const char service[] = "dev.sinty.TranslateService";
static const char world[] = "fotone-translate";

#define NODES \
    "const skip = /^(SCRIPT|STYLE|NOSCRIPT|TEXTAREA|CODE|PRE|SVG|MATH)$/;\n" \
    "const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, { acceptNode(n) {\n" \
    "  const p = n.parentElement;\n" \
    "  if (!p || skip.test(p.tagName.toUpperCase()) || p.isContentEditable || p.closest('[translate=\"no\"], .notranslate')) return NodeFilter.FILTER_REJECT;\n" \
    "  return /\\p{L}/u.test(n.nodeValue) ? NodeFilter.FILTER_ACCEPT : NodeFilter.FILTER_REJECT;\n" \
    "} });\n" \
    "const nodes = [];\n" \
    "for (let n = walker.nextNode(); n && nodes.length < 4000; n = walker.nextNode()) nodes.push(n);\n" \
    "const text = n => n.nodeValue.replace(/\\s+/g, ' ').trim();"

static fdn_string string(const char *text)
{
    return (fdn_string){ .data = text, .length = strlen(text) };
}

void fotone_translate_add_text(uintptr_t handle, const fdn_string *value)
{
    Job *job = (Job *) handle;
    g_ptr_array_add(job->texts, g_bytes_new(value->data, value->length));
}

uint64_t fotone_translate_text_count(uintptr_t handle)
{
    return ((Job *) handle)->texts->len;
}

fdn_string fotone_translate_source_text(uintptr_t handle, uint64_t index)
{
    Job *job = (Job *) handle;
    GBytes *bytes = g_ptr_array_index(job->texts, index);
    fdn_string value = { 0 };
    value.data = g_bytes_get_data(bytes, &value.length);
    if (!value.data)
        value.data = "";
    return value;
}

void fotone_translate_drop(uintptr_t handle)
{
    Job *job = (Job *) handle;
    g_clear_object(&job->web);
    g_clear_object(&job->conn);
    fotone_services_free_provider(&job->provider);
    g_ptr_array_unref(job->texts);
    g_free(job);
}

void fotone_translate_apply(uintptr_t handle, const fdn_string *value)
{
    Job *job = (Job *) handle;
    GString *script = g_string_new("(() => {" NODES "for (const [i, from, to] of ");
    g_string_append_len(script, value->data, value->length);
    g_string_append(script, ") if (nodes[i] && text(nodes[i]) === from)"
        " nodes[i].nodeValue = to; })()");
    webkit_web_view_evaluate_javascript(job->web, script->str, script->len, world,
        NULL, NULL, NULL, NULL);
    g_string_free(script, TRUE);
}

static void translated(GObject *source, GAsyncResult *result, gpointer data)
{
    Job *job = data;
    g_autoptr(GError) error = NULL;
    g_autoptr(GVariant) reply =
        g_dbus_connection_call_finish(G_DBUS_CONNECTION(source), result, &error);
    const char *text = "";
    if (reply)
        g_variant_get_child(reply, 0, "&s", &text);
    else if (error)
        fprintf(stderr, "warning: fotone translate: %s\n", error->message);
    const fdn_string value = string(text);
    fotone_webview_translated((uintptr_t) job, &job->state, &value, reply != NULL);
}

void fotone_translate_request(uintptr_t handle, const fdn_string *value)
{
    Job *job = (Job *) handle;
    g_autofree char *request = g_strndup(value->data, value->length);
    g_dbus_connection_call(job->conn, job->provider.bus, job->provider.path, service,
        "Translate", g_variant_new("(sss)", request, "", ""), G_VARIANT_TYPE("(sss)"),
        G_DBUS_CALL_FLAGS_NONE, 30000, NULL, translated, job);
}

static void collected(GObject *source, GAsyncResult *result, gpointer data)
{
    (void) data;
    WebKitWebView *web = WEBKIT_WEB_VIEW(source);
    g_autoptr(JSCValue) value = webkit_web_view_evaluate_javascript_finish(web, result, NULL);
    if (!value)
        return;
    g_autofree char *raw = jsc_value_to_string(value);
    if (!raw)
        return;

    Job *job = g_new0(Job, 1);
    job->texts = g_ptr_array_new_with_free_func((GDestroyNotify) g_bytes_unref);
    const fdn_string input = string(raw);
    if (!fotone_webview_load_translation((uintptr_t) job, &input)
        || !fotone_services_find(service, &job->provider)) {
        fotone_translate_drop((uintptr_t) job);
        return;
    }
    job->conn = g_bus_get_sync(G_BUS_TYPE_SESSION, NULL, NULL);
    if (!job->conn) {
        fotone_translate_drop((uintptr_t) job);
        return;
    }
    job->web = g_object_ref(web);
    fotone_webview_translate_next((uintptr_t) job, &job->state);
}

bool fotone_translate_available(void)
{
    return fotone_services_available(service);
}

void fotone_translate_page(void *web)
{
    const char collect[] = "(() => {" NODES "return JSON.stringify(nodes.map(text)); })()";
    webkit_web_view_evaluate_javascript(WEBKIT_WEB_VIEW(web), collect, -1, world, NULL,
        NULL, collected, NULL);
}
