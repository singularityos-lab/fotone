#include <math.h>
#include <stdbool.h>
#include <stdint.h>
#include <string.h>

extern bool fotone_webview_accent_hex(double, double, double, uint8_t *);

bool fotone_accent_test_output(void)
{
    uint8_t out[8];
    if (!fotone_webview_accent_hex(0.2078, 0.5176, 0.8941, out)
        || memcmp(out, "#3584e4", sizeof(out)))
        return false;
    if (!fotone_webview_accent_hex(-0.0, 0.5, 1, out)
        || memcmp(out, "#0080ff", sizeof(out)))
        return false;
    return !fotone_webview_accent_hex(-1, 0, 0, out)
        && !fotone_webview_accent_hex(0, 1.01, 0, out)
        && !fotone_webview_accent_hex(0, 0, NAN, out)
        && !fotone_webview_accent_hex(0, INFINITY, 0, out);
}
