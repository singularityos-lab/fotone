#include "a11y.h"

#include <gtk/gtk.h>
#include <gtk/a11y/gtkatspi.h>
#include <stdint.h>
#include <string.h>

extern size_t fotone_webview_accessible_path(const uint8_t *, size_t);

static const char key[] = "fotone-a11y-socket";
static GtkAccessibleInterface *parent_iface;

static GtkAccessible *first_child(GtkAccessible *self)
{
    GtkAccessible *child = g_object_get_data(G_OBJECT(self), key);
    return child ? g_object_ref(child) : parent_iface->get_first_accessible_child(self);
}

static void iface_init(gpointer iface, gpointer data)
{
    (void) data;
    GtkAccessibleInterface *i = iface;
    parent_iface = g_type_interface_peek_parent(i);
    const GTypeInterface head = i->g_iface;
    *i = *parent_iface;
    i->g_iface = head;
    i->get_first_accessible_child = first_child;
}

void fotone_gtk_accessible_implement(GType type)
{
    const GInterfaceInfo info = { .interface_init = iface_init };
    g_type_add_interface_static(type, GTK_TYPE_ACCESSIBLE, &info);
}

void fotone_gtk_accessible_plugged(WPEView *view, const char *plug, void *data)
{
    (void) view;
    if (!plug)
        return;

    const size_t path_start = fotone_webview_accessible_path((const uint8_t *) plug, strlen(plug));
    if (!path_start)
        return;

    char *bus = g_strndup(plug, path_start - 1);
    GError *error = NULL;
    GtkAccessible *socket = gtk_at_spi_socket_new(bus, plug + path_start, &error);
    g_free(bus);
    if (!socket) {
        g_clear_error(&error);
        return;
    }
    gtk_accessible_set_accessible_parent(socket, GTK_ACCESSIBLE(data), NULL);
    g_object_set_data_full(G_OBJECT(data), key, socket, g_object_unref);
}

void fotone_gtk_accessible_clear(void *widget)
{
    g_object_set_data(G_OBJECT(widget), key, NULL);
}
