#include <stdarg.h>

extern void *fotone_proxy_legacy_dirs_new(void);
extern int fotone_proxy_legacy_dirs_kind(const char *);
extern void fotone_proxy_legacy_dirs_set(void *, const char *, const char *);
extern void fotone_proxy_legacy_dirs_ephemeral(void *, int);
extern void *fotone_proxy_legacy_dirs_create(void *);

void *webkit_website_data_manager_new(const char *name, ...)
{
    void *dirs = fotone_proxy_legacy_dirs_new();
    va_list args;
    va_start(args, name);
    while (name) {
        switch (fotone_proxy_legacy_dirs_kind(name)) {
        case 1: fotone_proxy_legacy_dirs_set(dirs, name, va_arg(args, const char *)); break;
        case 2: fotone_proxy_legacy_dirs_ephemeral(dirs, va_arg(args, int)); break;
        case 3: (void)va_arg(args, double); break;
        default: goto done;
        }
        name = va_arg(args, const char *);
    }
done:
    va_end(args);
    return fotone_proxy_legacy_dirs_create(dirs);
}
