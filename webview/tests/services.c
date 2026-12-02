#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

typedef struct {
    const char *data;
    size_t length;
    uint8_t owned;
} fdn_string;

typedef struct {
    char *bus, *path;
} Provider;

typedef struct {
    const char *id, *name;
} Device;

extern bool fotone_webview_find_provider(const fdn_string *, Provider *);
extern size_t fotone_webview_select_nearby(uintptr_t, size_t, uintptr_t, size_t);
extern const char *fotone_webview_nearby_name(const char *, const char *);

static size_t read_index, opens, closes;

const char *fotone_services_user_data(void)
{
    return "/user";
}

const char *fotone_services_system_data(size_t index)
{
    return index == 0 ? "/system" : NULL;
}

uintptr_t fotone_services_open_directory(const char *base, const char *app, const char *group)
{
    ++opens;
    read_index = 0;
    if (strcmp(app, "singularity") || strcmp(group, "capabilities"))
        return 0;
    if (!strcmp(base, "/user"))
        return 1;
    return !strcmp(base, "/system") ? 2 : 0;
}

void fotone_services_close_directory(uintptr_t directory)
{
    if (directory == 1 || directory == 2)
        ++closes;
}

bool fotone_services_next_entry(uintptr_t directory, fdn_string *out)
{
    static const char *const files[] = { "skip.INI", "provider.ini" };
    if ((directory != 1 && directory != 2) || read_index >= sizeof(files) / sizeof(*files))
        return false;
    const char *name = files[read_index++];
    *out = (fdn_string){ name, strlen(name), 0 };
    return true;
}

bool fotone_services_read_provider(uintptr_t directory, const fdn_string *name,
    const fdn_string *expected, Provider *out)
{
    if (strcmp(name->data, "provider.ini"))
        return false;
    if (strcmp(expected->data, "dev.sinty.User") && directory == 1)
        return false;
    out->bus = directory == 1 ? "dev.sinty.User" : "dev.sinty.System";
    out->path = "/provider";
    return true;
}

bool fotone_services_add_device(uintptr_t list, size_t index, uintptr_t out, size_t slot)
{
    if (list != 1 || index % 2 == 0)
        return false;
    ((size_t *) out)[slot] = index;
    return true;
}

bool fotone_services_test_scan(void)
{
    const fdn_string user = { "dev.sinty.User", 14, 0 };
    const fdn_string system = { "dev.sinty.System", 16, 0 };
    Provider provider;
    opens = closes = 0;
    if (!fotone_webview_find_provider(&user, &provider) || strcmp(provider.bus, user.data)
        || opens != 1 || closes != 1)
        return false;
    if (!fotone_webview_find_provider(&system, &provider) || strcmp(provider.bus, system.data)
        || opens != 3 || closes != 3)
        return false;

    size_t output[] = { 0, 0, 0 };
    if (fotone_webview_select_nearby(1, 8, (uintptr_t) output, 2) != 2
        || output[0] != 1 || output[1] != 3 || output[2] != 0)
        return false;
    return !strcmp(fotone_webview_nearby_name("device-1", NULL), "device-1")
        && !strcmp(fotone_webview_nearby_name("device-1", "Laptop"), "Laptop")
        && !strcmp(fotone_webview_nearby_name("device-1", ""), "");
}
