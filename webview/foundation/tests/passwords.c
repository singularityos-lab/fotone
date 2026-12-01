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
    size_t user, password;
} PasswordFields;

typedef struct {
    const char *name;
    bool present;
} Field;

extern bool fotone_webview_pick_password_fields(uintptr_t, size_t, PasswordFields *);

fdn_string fotone_password_field_name(uintptr_t fields, size_t index)
{
    const char *name = ((const Field *) fields)[index].name;
    return (fdn_string){ name, strlen(name), 0 };
}

bool fotone_password_field_has_value(uintptr_t fields, size_t index)
{
    return ((const Field *) fields)[index].present;
}

bool fotone_password_test_selection(void)
{
    const Field fields[] = {
        { "irrelevant", true }, { "email", true }, { "pwd", false },
        { "PASSWORD", true }, { "remember", true },
    };
    PasswordFields choice;
    if (!fotone_webview_pick_password_fields((uintptr_t) fields, 5, &choice)
        || choice.user != 1 || choice.password != 3)
        return false;
    if (!fotone_webview_pick_password_fields((uintptr_t) &fields[3], 2, &choice)
        || choice.user != 1 || choice.password != 0)
        return false;
    return !fotone_webview_pick_password_fields((uintptr_t) fields, 3, &choice)
        && !fotone_webview_pick_password_fields((uintptr_t) &fields[2], 2, &choice);
}
