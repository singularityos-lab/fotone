#ifndef FOTONE_A11Y_H
#define FOTONE_A11Y_H

#include <glib-object.h>

typedef struct _WPEView WPEView;

void fotone_gtk_accessible_implement(GType);
void fotone_gtk_accessible_plugged(WPEView *, const char *, void *);
void fotone_gtk_accessible_clear(void *);

#endif
