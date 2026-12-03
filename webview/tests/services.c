#include <dlfcn.h>
#include <gio/gio.h>
#include <glib/gstdio.h>
#include <stdbool.h>
#include <stddef.h>
#include <string.h>

typedef struct {
    char *bus, *path;
} Provider;

typedef struct {
    char *id, *name;
} Device;

extern bool fotone_webview_find_provider(const char *, Provider *);
extern size_t fotone_webview_select_nearby(GVariant *, Device *, size_t);
extern const char *fotone_webview_nearby_name(const char *, const char *);

static const char *fixture_user;
static const char *fixture_system[2];

const char *g_get_user_data_dir(void)
{
    if (fixture_user)
        return fixture_user;
    const char *(*get)(void);
    void *symbol = dlsym(RTLD_NEXT, "g_get_user_data_dir");
    _Static_assert(sizeof(get) == sizeof(symbol), "POSIX function pointer size");
    memcpy(&get, &symbol, sizeof(get));
    g_assert_nonnull(get);
    return get();
}

const char *const *g_get_system_data_dirs(void)
{
    if (fixture_system[0])
        return fixture_system;
    const char *const *(*get)(void);
    void *symbol = dlsym(RTLD_NEXT, "g_get_system_data_dirs");
    _Static_assert(sizeof(get) == sizeof(symbol), "POSIX function pointer size");
    memcpy(&get, &symbol, sizeof(get));
    g_assert_nonnull(get);
    return get();
}

static char *fixture_path(const char *root, const char *file)
{
    return g_build_filename(root, "singularity", "capabilities", file, NULL);
}

static void write_capability(const char *root, const char *file,
    const char *interface, const char *bus, const char *path)
{
    g_autofree char *dir = fixture_path(root, NULL);
    g_assert_cmpint(g_mkdir_with_parents(dir, 0700), ==, 0);
    g_autofree char *dest = fixture_path(root, file);
    g_autofree char *body = g_strdup_printf(
        "[Capability]\nInterface=%s\nBusName=%s\nObjectPath=%s\n", interface, bus, path);
    g_assert_true(g_file_set_contents(dest, body, -1, NULL));
}

static void remove_capabilities(const char *root)
{
    g_autofree char *dir = fixture_path(root, NULL);
    GDir *files = g_dir_open(dir, 0, NULL);
    g_assert_nonnull(files);
    const char *file;
    while ((file = g_dir_read_name(files))) {
        g_autofree char *path = fixture_path(root, file);
        g_assert_cmpint(g_remove(path), ==, 0);
    }
    g_dir_close(files);
    g_assert_cmpint(g_rmdir(dir), ==, 0);
    g_autofree char *parent = g_build_filename(root, "singularity", NULL);
    g_assert_cmpint(g_rmdir(parent), ==, 0);
    g_assert_cmpint(g_rmdir(root), ==, 0);
}

char *fotone_services_test_setup_translation(void)
{
    char *root = g_dir_make_tmp("fotone-translation-XXXXXX", NULL);
    g_assert_nonnull(root);
    fixture_user = root;
    write_capability(root, "translate.ini", "dev.sinty.TranslateService",
        "dev.sinty.System", "/provider");
    return root;
}

void fotone_services_test_remove_translation(char *root)
{
    fixture_user = NULL;
    remove_capabilities(root);
    g_free(root);
}

static void expect_provider(const char *interface, const char *name)
{
    Provider provider = { 0 };
    g_assert_true(fotone_webview_find_provider(interface, &provider));
    g_assert_cmpstr(provider.bus, ==, name);
    g_assert_cmpstr(provider.path, ==, "/provider");
    g_free(provider.bus);
    g_free(provider.path);
}

static void add_device(GVariantBuilder *list, const char *id, const char *name,
    bool paired, bool reachable)
{
    g_variant_builder_open(list, G_VARIANT_TYPE_VARDICT);
    g_variant_builder_add(list, "{sv}", "paired", g_variant_new_boolean(paired));
    g_variant_builder_add(list, "{sv}", "reachable", g_variant_new_boolean(reachable));
    if (id) g_variant_builder_add(list, "{sv}", "id", g_variant_new_string(id));
    if (name) g_variant_builder_add(list, "{sv}", "name", g_variant_new_string(name));
    g_variant_builder_close(list);
}

bool fotone_services_test_scan(void)
{
    g_autofree char *root = g_dir_make_tmp("fotone-capabilities-XXXXXX", NULL);
    g_assert_nonnull(root);
    g_autofree char *user = g_build_filename(root, "user", NULL);
    g_autofree char *system = g_build_filename(root, "system", NULL);
    fixture_user = user;
    fixture_system[0] = system;
    write_capability(user, "provider.ini", "dev.sinty.User", "dev.sinty.User", "/provider");
    write_capability(user, "skip.INI", "dev.sinty.System", "dev.sinty.Wrong", "/provider");
    write_capability(user, "bad.ini", "dev.sinty.System", "broken", "broken");
    write_capability(system, "user.ini", "dev.sinty.User", "dev.sinty.Wrong", "/provider");
    write_capability(system, "system.ini", "dev.sinty.System", "dev.sinty.System", "/provider");
    expect_provider("dev.sinty.User", "dev.sinty.User");
    expect_provider("dev.sinty.System", "dev.sinty.System");
    Provider missing = { 0 };
    g_assert_false(fotone_webview_find_provider("dev.sinty.Missing", &missing));
    g_assert_null(missing.bus);
    g_assert_null(missing.path);
    fixture_user = NULL;
    fixture_system[0] = NULL;
    remove_capabilities(user);
    remove_capabilities(system);
    g_assert_cmpint(g_rmdir(root), ==, 0);

    GVariantBuilder list;
    g_variant_builder_init(&list, G_VARIANT_TYPE("aa{sv}"));
    add_device(&list, "offline", "Offline", true, false);
    add_device(&list, "first", NULL, true, true);
    add_device(&list, NULL, "No ID", true, true);
    add_device(&list, "second", "Laptop", true, true);
    add_device(&list, "third", "", true, true);
    g_autoptr(GVariant) entries = g_variant_ref_sink(g_variant_builder_end(&list));
    Device devices[4] = { 0 };
    g_assert_cmpuint(fotone_webview_select_nearby(entries, devices, 2), ==, 2);
    g_assert_null(devices[2].id);
    g_assert_cmpstr(devices[0].id, ==, "first");
    g_assert_cmpstr(devices[0].name, ==, "first");
    g_assert_cmpstr(devices[1].id, ==, "second");
    g_assert_cmpstr(devices[1].name, ==, "Laptop");
    for (unsigned i = 0; i < 2; ++i) {
        g_free(devices[i].id);
        g_free(devices[i].name);
    }
    return !strcmp(fotone_webview_nearby_name("device-1", ""), "");
}
