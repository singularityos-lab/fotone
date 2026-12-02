#ifndef FOTONE_H3_TRANSPORT_H
#define FOTONE_H3_TRANSPORT_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef struct {
    const uint8_t *method;
    size_t method_len;
    const uint8_t *path;
    size_t path_len;
    const uint8_t *headers;
    size_t headers_len;
} FotoneH3RequestBytes;

typedef struct {
    void (*header)(uintptr_t, const uint8_t *, size_t, const uint8_t *, size_t);
    void (*data)(uintptr_t, const uint8_t *, size_t);
    void (*done)(uintptr_t, bool);
} FotoneH3TransportSink;

uintptr_t fotone_transport_open(const uint8_t *, size_t, uint16_t);
int fotone_transport_fd(uintptr_t);
int fotone_transport_timeout(uintptr_t, uint64_t);
bool fotone_transport_ready(uintptr_t);
bool fotone_transport_active(uintptr_t);
bool fotone_transport_tick(uintptr_t, bool);
void fotone_transport_fail(uintptr_t);
void fotone_transport_close(uintptr_t);
uint64_t fotone_transport_clock(void);

uintptr_t fotone_transport_request(const FotoneH3RequestBytes *, uintptr_t, const FotoneH3TransportSink *);
void fotone_transport_request_free(uintptr_t);
void fotone_transport_submit(uintptr_t, uintptr_t);
void fotone_transport_cancel(uintptr_t, uintptr_t);
bool fotone_transport_finished(uintptr_t);

#endif
