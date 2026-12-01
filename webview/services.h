#ifndef FOTONE_SERVICES_H
#define FOTONE_SERVICES_H

#include <gio/gio.h>
#include <stdbool.h>
#include <stddef.h>

#define FOTONE_TRANSLATE_INTERFACE "dev.sinty.Translate1"

typedef struct {
    char *bus, *path;
} FotoneProvider;

typedef struct {
    char *id, *name;
} FotoneDevice;

bool fotone_services_find(const char *, FotoneProvider *);
bool fotone_services_available(const char *);
void fotone_services_free_provider(FotoneProvider *);
void fotone_services_call(const char *, const char *, GVariant *);

size_t fotone_services_nearby_devices(FotoneDevice *, size_t);
void fotone_services_free_devices(FotoneDevice *, size_t);
void fotone_services_share_url(const char *, const char *);

#endif
