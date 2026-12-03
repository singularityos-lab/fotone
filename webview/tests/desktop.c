#include <gio/gio.h>
#include <stdbool.h>
#include <string.h>

static GApplication *application;

void fotone_desktop_test_setup(bool available)
{
    g_unsetenv("PIPEWIRE_PROPS");
    g_unsetenv("PULSE_PROP");
    if (!available) {
        g_setenv("PIPEWIRE_PROPS", "", 1);
        return;
    }
    g_set_application_name("My \"App'");
    application = g_application_new("org.example.App", G_APPLICATION_DEFAULT_FLAGS);
    g_application_set_default(application);
}

bool fotone_desktop_test_published(void)
{
    return g_strcmp0(g_getenv("PIPEWIRE_PROPS"),
        "{ application.name = \"My  App \" application.id = \"org.example.App\" }") == 0
        && g_strcmp0(g_getenv("PULSE_PROP"),
        "application.name='My  App ' application.id='org.example.App'") == 0;
}

void fotone_desktop_test_cleanup(void)
{
    g_application_set_default(NULL);
    g_clear_object(&application);
    g_unsetenv("PIPEWIRE_PROPS");
    g_unsetenv("PULSE_PROP");
}

const unsigned char *fotone_desktop_test_long_name(void)
{
    static unsigned char bytes[130];
    memset(bytes, 'x', 129);
    bytes[127] = 0xc3;
    bytes[128] = 0xa9;
    return bytes;
}
