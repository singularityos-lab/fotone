#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

typedef struct {
    const char *data;
    size_t length;
    uint8_t owned;
} fdn_string;

extern int fotone_foundation_h3_cli(bool, const fdn_string *, bool, const fdn_string *);

int main(int argc, char **argv)
{
    const char *url = argc > 1 ? argv[1] : "";
    const char *count = argc > 2 ? argv[2] : "";
    const fdn_string raw = { .data = url, .length = strlen(url) };
    const fdn_string number = { .data = count, .length = strlen(count) };
    return fotone_foundation_h3_cli(argc > 1, &raw, argc > 2, &number);
}

void fotone_cli_usage(void)
{
    fputs("usage: fotone-h3 https://host/path [count]\n", stderr);
}

void fotone_cli_summary(uint16_t status, size_t ok, size_t count, size_t size,
    uint64_t handshake, uint64_t elapsed)
{
    printf("status=%u ok=%zu/%zu bytes=%zu handshake_ms=%.1f total_ms=%.1f\n",
        (unsigned)status, ok, count, size, (double)handshake / 1e6, (double)elapsed / 1e6);
}

void fotone_cli_error(const fdn_string *prefix, const fdn_string *detail)
{
    fprintf(stderr, "%.*s: %.*s\n", (int)prefix->length, prefix->data,
        (int)detail->length, detail->data);
}
