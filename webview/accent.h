#ifndef FOTONE_ACCENT_H
#define FOTONE_ACCENT_H

typedef void (*FotoneAccentSet)(void *, const char *);
void fotone_portal_accent_follow(void *, FotoneAccentSet);

#endif
