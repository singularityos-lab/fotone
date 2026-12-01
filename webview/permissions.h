#ifndef FOTONE_PERMISSIONS_H
#define FOTONE_PERMISSIONS_H

#include <stdbool.h>
#include <stdint.h>

#define FOTONE_PERMISSION_APP_KEY "fotone-app-id"
#define FOTONE_PERMISSION_CAMERA 1
#define FOTONE_PERMISSION_MICROPHONE 2
#define FOTONE_PERMISSION_LOCATION 3
#define FOTONE_PERMISSION_NOTIFICATIONS 4

const uint8_t *fotone_permission_app(void *);
int32_t fotone_webview_permission_decision(const uint8_t *, uint8_t, uint8_t);
void fotone_webview_store_permission(const uint8_t *, uint8_t, bool);

#endif
