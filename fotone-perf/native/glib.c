#include <glib.h>
#include <glib/gstdio.h>
#include <string.h>
#include <foundation/runtime_core.h>
#include "pages.h"

static fdn_string copyText(const char *data)
{
    const fdn_string span = fdn_string_static(data, strlen(data));
    return foundation_runtime_string_copy(&span);
}

fdn_string fotone_perf_page(size_t index)
{
    return fdn_string_static(pages[index].data, pages[index].length);
}

void fotone_perf_mkdir(const fdn_string *path)
{
    char *dir = g_strndup(path->data, path->length);
    g_mkdir_with_parents(dir, 0700);
    g_free(dir);
}

bool fotone_perf_read(const fdn_string *path, fdn_string *out)
{
    char *name = g_strndup(path->data, path->length);
    char *data = NULL;
    const gboolean ok = g_file_get_contents(name, &data, NULL, NULL);
    g_free(name);
    if (!ok)
        return false;
    *out = copyText(data);
    g_free(data);
    return true;
}

bool fotone_perf_write(const fdn_string *path, const fdn_string *data, fdn_string *error)
{
    char *name = g_strndup(path->data, path->length);
    GError *err = NULL;
    const gboolean ok = g_file_set_contents(name, data->data, data->length, &err);
    g_free(name);
    if (!ok) {
        *error = copyText(err->message);
        g_error_free(err);
    }
    return ok;
}

bool fotone_perf_spawn(const fdn_string *program, const fdn_string *uri, const fdn_string *cache,
                       fdn_string *output, fdn_string *error, int *status)
{
    char *viewer = g_strndup(program->data, program->length);
    char *url = g_strndup(uri->data, uri->length);
    char *cache_dir = g_strndup(cache->data, cache->length);
    char *argv[] = { viewer, "--perf", url, NULL };
    char **env = g_environ_setenv(g_get_environ(), "XDG_CACHE_HOME", cache_dir, TRUE);
    char *data = NULL;
    GError *err = NULL;
    const gboolean ok = g_spawn_sync(NULL, argv, env, G_SPAWN_STDERR_TO_DEV_NULL,
                                     NULL, NULL, &data, NULL, status, &err);
    g_strfreev(env);
    g_free(cache_dir);
    g_free(url);
    g_free(viewer);
    if (!ok) {
        *error = copyText(err->message);
        g_error_free(err);
        return false;
    }
    *output = copyText(data);
    g_free(data);
    return true;
}

fdn_string fotone_perf_shortest(double value)
{
    char text[64];
    for (int digits = 1; digits <= 17; digits++) {
        char format[8];
        g_snprintf(format, sizeof format, "%%.%dg", digits);
        g_ascii_formatd(text, sizeof text, format, value);
        if (g_ascii_strtod(text, NULL) == value)
            break;
    }
    return copyText(text);
}
