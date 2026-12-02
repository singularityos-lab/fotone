#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

typedef struct fdn_string {
    const char *data;
    size_t length;
    uint8_t owned;
} fdn_string;

static bool setup;
static bool published;

fdn_string fotone_desktop_span(const fdn_string *input, uint64_t start, uint64_t end)
{
    return (fdn_string){ input->data + start, end - start, 0 };
}

bool fotone_desktop_set_frame(size_t widget, uint32_t mode, uint32_t strength)
{
    return widget == 11 && mode == 3 && strength == 60;
}

bool fotone_desktop_audio_names(fdn_string *name, fdn_string *id)
{
    if (!setup)
        return false;
    *name = (fdn_string){ "My \"App'", 8, 0 };
    *id = (fdn_string){ "org.example.App", 15, 0 };
    return true;
}

static bool equals(const fdn_string *value, const char *expected)
{
    return value->length == strlen(expected) && !memcmp(value->data, expected, value->length);
}

void fotone_desktop_audio_env(const fdn_string *pipewire, const fdn_string *pulse)
{
    published = equals(pipewire, "{ application.name = \"My  App \" application.id = \"org.example.App\" }") &&
                equals(pulse, "application.name='My  App ' application.id='org.example.App'");
}

void fotone_desktop_test_setup(bool available)
{
    setup = available;
    published = false;
}

bool fotone_desktop_test_published(void)
{
    return published;
}

fdn_string fotone_desktop_test_long_name(void)
{
    static char bytes[129];
    memset(bytes, 'x', sizeof bytes);
    bytes[127] = (char)0xc3;
    bytes[128] = (char)0xa9;
    return (fdn_string){ bytes, sizeof bytes, 0 };
}
