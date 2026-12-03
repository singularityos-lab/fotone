#include <gio/gio.h>
#include <stdbool.h>
#include <string.h>

typedef struct _WebKitWebView WebKitWebView;
typedef struct _JSCValue JSCValue;

extern void fotone_context_translate_page(void *, void *, void *);
extern char *fotone_services_test_setup_translation(void);
extern void fotone_services_test_remove_translation(char *);

static GObject *view;
static GObject *bus;
static GAsyncReadyCallback ready;
static gpointer job;
static GVariant *reply;
static unsigned requests, applied;
static bool collect, failed;

void webkit_web_view_evaluate_javascript(WebKitWebView *web,
    const char *script, gssize size, const char *world, const char *source,
    GCancellable *cancel, GAsyncReadyCallback callback, gpointer data)
{
    g_assert_true((GObject *) web == view);
    g_assert_cmpstr(world, ==, "fotone-translate");
    g_assert_null(source);
    g_assert_null(cancel);
    g_assert_null(data);
    if (callback) {
        g_assert_cmpint(size, ==, -1);
        g_assert_true(g_str_has_suffix(script,
            "return JSON.stringify(nodes.map(text)); })()"));
        collect = true;
        callback(view, NULL, NULL);
        return;
    }
    const char *expected = "[[0,\"one\",\" uno\\n  uno \"]]";
    g_assert_cmpint(size, ==, (gssize) strlen(script));
    g_assert_nonnull(strstr(script, expected));
    ++applied;
}

JSCValue *webkit_web_view_evaluate_javascript_finish(WebKitWebView *web,
    GAsyncResult *result, GError **error)
{
    g_assert_true((GObject *) web == view);
    g_assert_null(result);
    g_assert_null(error);
    return (JSCValue *) g_object_ref(view);
}

char *jsc_value_to_string(JSCValue *value)
{
    g_assert_true((GObject *) value == view);
    return g_strdup("[\"one\",\"two\"]");
}

void fotone_translate_test_request(GDBusConnection *connection,
    const gchar *name, const gchar *path, GVariant *parameters,
    const GVariantType *reply_type, gint timeout,
    GAsyncReadyCallback callback, gpointer data)
{
    static const char *const expected[] = { "one\ntwo", "one", "two" };
    g_assert_cmpstr(name, ==, "dev.sinty.System");
    g_assert_cmpstr(path, ==, "/provider");
    g_assert_true(g_variant_type_equal(reply_type, G_VARIANT_TYPE("(sss)")));
    g_assert_cmpint(timeout, ==, 30000);
    g_assert_nonnull(callback);
    g_assert_nonnull(data);
    g_assert_cmpuint(requests, <, G_N_ELEMENTS(expected));
    const char *text, *source, *target;
    g_variant_get(parameters, "(&s&s&s)", &text, &source, &target);
    g_assert_cmpstr(text, ==, expected[requests]);
    g_assert_cmpstr(source, ==, "");
    g_assert_cmpstr(target, ==, "");
    g_variant_unref(g_variant_ref_sink(parameters));
    if (requests == 0) {
        bus = G_OBJECT(connection);
        g_object_add_weak_pointer(bus, (gpointer *) &bus);
    } else {
        g_assert_true(bus == G_OBJECT(connection));
    }
    ++requests;
    ready = callback;
    job = data;
}

GVariant *g_dbus_connection_call_finish(GDBusConnection *connection,
    GAsyncResult *result, GError **error)
{
    g_assert_true(G_OBJECT(connection) == bus);
    g_assert_null(result);
    if (failed) {
        g_set_error_literal(error, G_IO_ERROR, G_IO_ERROR_FAILED, "fixture");
        return NULL;
    }
    return g_variant_ref(reply);
}

static void respond(const char *text)
{
    g_assert_nonnull(ready);
    GAsyncReadyCallback callback = ready;
    ready = NULL;
    failed = text == NULL;
    reply = failed ? NULL : g_variant_ref_sink(g_variant_new("(sss)", text, "", ""));
    callback(bus, NULL, job);
    g_clear_pointer(&reply, g_variant_unref);
}

bool fotone_translate_test_sequence(void)
{
    char *root = fotone_services_test_setup_translation();
    view = g_object_new(G_TYPE_OBJECT, NULL);
    g_object_add_weak_pointer(view, (gpointer *) &view);
    requests = 0;
    applied = 0;
    collect = false;
    fotone_context_translate_page(NULL, NULL, view);
    g_assert_true(collect);
    g_assert_cmpuint(requests, ==, 1);
    g_object_unref(view);
    g_assert_nonnull(view);
    respond("mismatch");
    g_assert_cmpuint(requests, ==, 2);
    g_assert_cmpuint(applied, ==, 0);
    respond(" uno\n  uno ");
    g_assert_cmpuint(requests, ==, 3);
    g_assert_cmpuint(applied, ==, 1);
    respond(NULL);
    fotone_services_test_remove_translation(root);
    return view == NULL && bus == NULL && ready == NULL && applied == 1;
}
