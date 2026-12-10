#ifndef SIT_WEB_VIEW_H
#define SIT_WEB_VIEW_H

#include <sit/sit.h>
#include <wpe/webkit.h>

G_BEGIN_DECLS

#define SIT_TYPE_WEB_VIEW (sit_web_view_get_type ())

typedef struct _SitWebView SitWebView;

GType          sit_web_view_get_type     (void);
SitWidget     *sit_web_view_new          (void);
SitWidget     *sit_web_view_new_with_web_view (WebKitWebView *web_view);
WPEDisplay    *sit_web_view_get_display  (void);
WebKitWebView *sit_web_view_get_web_view (SitWebView *self);
void           sit_web_view_load_uri     (SitWebView *self,
                                          const char *uri);
void           sit_web_view_set_transparent (SitWebView *self,
                                             gboolean    transparent);
gboolean       sit_web_view_get_transparent (SitWebView *self);
GdkTexture    *sit_web_view_get_frame    (SitWebView *self);
GdkTexture    *sit_web_view_texture_from_image (WebKitImage *image);
GdkTexture    *sit_web_view_texture_from_icons (WebKitImageList *icons);
gboolean       sit_web_view_show_devtools (SitWebView *self);
void           sit_web_view_translate    (SitWebView *self);
void           sit_web_view_set_passwords (SitWebView *self,
                                           gboolean    enabled);
gboolean       sit_web_view_get_passwords (SitWebView *self);
SitWidget     *sit_web_view_new_for_web_app (const char *app_id);
char          *sit_web_view_install_web_app (SitWebView *self,
                                             const char *name,
                                             GError    **error);

void           sit_web_view_print        (SitWebView       *self,
                                          SitWindow        *parent,
                                          SitPrintSettings *settings,
                                          SitPageSetup     *page_setup,
                                          gboolean          dialog,
                                          void            (*done) (gpointer user_data, gboolean printed),
                                          gpointer          user_data);

gboolean       sit_web_view_install_rule_set (const char *id,
                                              const char *rules,
                                              void      (*done) (gboolean compiled, const GError *error, gpointer user_data),
                                              gpointer    user_data,
                                              GError    **error);
void           sit_web_view_remove_rule_set (const char *id);

char          *sit_web_view_install_extension (const char  *path,
                                               GError     **error);
void           sit_web_view_remove_extension  (const char  *id);
char         **sit_web_view_list_extensions   (void);
char          *sit_web_view_get_extension_action (const char *id);
void           sit_web_view_click_extension_action (const char *id);

void           sit_web_view_set_tab      (SitWebView *self,
                                          gboolean    tab);
gboolean       sit_web_view_get_tab      (SitWebView *self);
int            sit_web_view_get_tab_id   (SitWebView *self);

typedef SitWebView *(*SitWebExtensionOpenTab) (const char *uri,
                                               gboolean    active,
                                               gpointer    user_data);
typedef void (*SitWebExtensionTabCall) (SitWebView *view,
                                        gpointer    user_data);
typedef void (*SitWebExtensionIdCall) (const char *id,
                                       gpointer    user_data);

typedef struct {
  SitWebExtensionOpenTab open_tab;
  SitWebExtensionTabCall close_tab;
  SitWebExtensionTabCall activate_tab;
  SitWebExtensionIdCall  action_changed;
  SitWebExtensionIdCall  open_popup;
  gpointer               user_data;
} SitWebExtensionHost;

void           sit_web_view_set_extension_host (const SitWebExtensionHost *host);

G_END_DECLS

#endif
