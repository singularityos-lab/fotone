#include <cairo.h>
#include <gtk/gtk.h>
#include <wpe/webkit.h>
#include <fotone.h>

#define FOUNDATION_LIBRARY_STATIC
#include "fotone_webview.h"

static_assert(GDK_TOPLEVEL_STATE_SUSPENDED == 65536 && WPE_SETTINGS_SOURCE_PLATFORM == 0 &&
    sizeof(fotone_webview_WebPreferences) == 48 && sizeof(GdkRectangle) == 16);
static_assert(WPE_PIXEL_FORMAT_ARGB8888 == 0 && GDK_MEMORY_B8G8R8A8_PREMULTIPLIED == 0 &&
    sizeof(WPERectangle) == 16 && sizeof(cairo_rectangle_int_t) == 16);
static_assert(WEBKIT_MEDIA_CAPTURE_STATE_NONE == 0 && offsetof(GPtrArray, len) == sizeof(size_t));
static_assert(sizeof(WebKitColor) == 32 && alignof(WebKitColor) == 8 &&
    offsetof(WebKitColor, alpha) == 24);
static_assert(sizeof(GValue) == 24 && alignof(GValue) == 8 &&
    offsetof(GValue, data) == 8 && G_CONNECT_AFTER == 1 && G_SIGNAL_MATCH_DATA == 16 &&
    G_SIGNAL_RUN_LAST == 2 && G_TYPE_BOOLEAN == 20);
static_assert(WEBKIT_USER_CONTENT_INJECT_TOP_FRAME == 1 &&
    WEBKIT_USER_CONTENT_INJECT_ALL_FRAMES == 0 &&
    WEBKIT_USER_SCRIPT_INJECT_AT_DOCUMENT_START == 0);
static_assert(WEBKIT_LOAD_COMMITTED == 2 && WEBKIT_LOAD_FINISHED == 3 &&
    WEBKIT_SCRIPT_DIALOG_ALERT == 0 && WEBKIT_SCRIPT_DIALOG_PROMPT == 2 &&
    GTK_ORIENTATION_HORIZONTAL == 0 && GTK_ORIENTATION_VERTICAL == 1 &&
    GTK_ALIGN_END == 2 && WEBKIT_CREDENTIAL_PERSISTENCE_FOR_SESSION == 1);

static_assert(GDK_ALT_MASK == 8);
static_assert(GDK_BUTTON1_MASK == 256);
static_assert(GDK_BUTTON2_MASK == 512);
static_assert(GDK_BUTTON3_MASK == 1024);
static_assert(GDK_BUTTON4_MASK == 2048);
static_assert(GDK_BUTTON5_MASK == 4096);
static_assert(GDK_BUTTON_PRESS == 2);
static_assert(GDK_BUTTON_RELEASE == 3);
static_assert(GDK_CONTROL_MASK == 4);
static_assert(GDK_ENTER_NOTIFY == 6);
static_assert(GDK_KEY_PRESS == 4);
static_assert(GDK_KEY_RELEASE == 5);
static_assert(GDK_LEAVE_NOTIFY == 7);
static_assert(GDK_LOCK_MASK == 2);
static_assert(GDK_META_MASK == 268435456);
static_assert(GDK_MOTION_NOTIFY == 1);
static_assert(GDK_SCROLL == 15);
static_assert(GDK_SCROLL_DOWN == 1);
static_assert(GDK_SCROLL_LEFT == 2);
static_assert(GDK_SCROLL_RIGHT == 3);
static_assert(GDK_SCROLL_UNIT_SURFACE == 1);
static_assert(GDK_SCROLL_UP == 0);
static_assert(GDK_SHIFT_MASK == 1);
static_assert(GDK_SOURCE_KEYBOARD == 2);
static_assert(GDK_SOURCE_PEN == 1);
static_assert(GDK_SOURCE_TOUCHPAD == 4);
static_assert(GDK_SOURCE_TOUCHSCREEN == 3);
static_assert(GDK_SOURCE_TRACKPOINT == 5);
static_assert(GDK_SUPER_MASK == 67108864);
static_assert(GDK_TOUCHPAD_GESTURE_PHASE_BEGIN == 0);
static_assert(GDK_TOUCHPAD_GESTURE_PHASE_END == 2);
static_assert(GDK_TOUCHPAD_GESTURE_PHASE_UPDATE == 1);
static_assert(GDK_TOUCHPAD_PINCH == 22);
static_assert(GDK_TOUCHPAD_SWIPE == 21);
static_assert(GDK_TOUCH_BEGIN == 17);
static_assert(GDK_TOUCH_CANCEL == 20);
static_assert(GDK_TOUCH_END == 19);
static_assert(GDK_TOUCH_UPDATE == 18);
static_assert(WPE_EVENT_KEYBOARD_KEY_DOWN == 7);
static_assert(WPE_EVENT_KEYBOARD_KEY_UP == 8);
static_assert(WPE_EVENT_POINTER_DOWN == 1);
static_assert(WPE_EVENT_POINTER_ENTER == 4);
static_assert(WPE_EVENT_POINTER_LEAVE == 5);
static_assert(WPE_EVENT_POINTER_MOVE == 3);
static_assert(WPE_EVENT_POINTER_UP == 2);
static_assert(WPE_EVENT_TOUCH_CANCEL == 12);
static_assert(WPE_EVENT_TOUCH_DOWN == 9);
static_assert(WPE_EVENT_TOUCH_MOVE == 11);
static_assert(WPE_EVENT_TOUCH_UP == 10);
static_assert(WPE_INPUT_SOURCE_KEYBOARD == 2);
static_assert(WPE_INPUT_SOURCE_MOUSE == 0);
static_assert(WPE_INPUT_SOURCE_PEN == 1);
static_assert(WPE_INPUT_SOURCE_TOUCHPAD == 4);
static_assert(WPE_INPUT_SOURCE_TOUCHSCREEN == 3);
static_assert(WPE_INPUT_SOURCE_TRACKPOINT == 5);
static_assert(WPE_MODIFIER_KEYBOARD_ALT == 4);
static_assert(WPE_MODIFIER_KEYBOARD_CAPS_LOCK == 16);
static_assert(WPE_MODIFIER_KEYBOARD_CONTROL == 1);
static_assert(WPE_MODIFIER_KEYBOARD_META == 8);
static_assert(WPE_MODIFIER_KEYBOARD_SHIFT == 2);
static_assert(WPE_MODIFIER_POINTER_BUTTON1 == 256);
static_assert(WPE_MODIFIER_POINTER_BUTTON2 == 512);
static_assert(WPE_MODIFIER_POINTER_BUTTON3 == 1024);
static_assert(WPE_MODIFIER_POINTER_BUTTON4 == 2048);
static_assert(WPE_MODIFIER_POINTER_BUTTON5 == 4096);

static_assert(sizeof(GtkWidget) == 32 &&
    offsetof(GObjectClass, set_property) == 24 &&
    offsetof(GObjectClass, get_property) == 32 &&
    offsetof(GObjectClass, dispose) == 40 &&
    offsetof(GObjectClass, constructed) == 72 &&
    offsetof(GtkWidgetClass, map) == 152 &&
    offsetof(GtkWidgetClass, unmap) == 160 &&
    offsetof(GtkWidgetClass, size_allocate) == 200 &&
    offsetof(GtkWidgetClass, snapshot) == 320);
static_assert((G_PARAM_READWRITE | G_PARAM_CONSTRUCT_ONLY | G_PARAM_STATIC_STRINGS) == 235);
static_assert((G_PARAM_READWRITE | G_PARAM_EXPLICIT_NOTIFY | G_PARAM_STATIC_STRINGS) == 1073742051);
static_assert(WEBKIT_CONTEXT_MENU_ACTION_INSPECT_ELEMENT == 26);
