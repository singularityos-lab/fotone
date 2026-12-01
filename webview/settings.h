#ifndef FOTONE_SETTINGS_H
#define FOTONE_SETTINGS_H

#include <stdbool.h>
#include <stdint.h>

typedef struct {
    double dpi;
    int32_t dark, reduced_motion, antialias, overlay;
    uint32_t blink_time, click_time, click_distance, drag_threshold;
    uint8_t hint, subpixel;
} FotonePreferences;

typedef void (*FotoneGtkSettingsChanged)(void *, void *, void *);

char *fotone_gtk_read_settings(void *, FotonePreferences *);
void fotone_gtk_follow_settings(void *, void *, FotoneGtkSettingsChanged);
bool fotone_gtk_enable_feature(const char *);
void fotone_webview_warm_scripts(void);

#endif
