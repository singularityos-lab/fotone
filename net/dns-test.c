#include <gio/gio.h>
#include <stdlib.h>
#include <string.h>

extern GResolver *fotone_dns_wrap(GResolver *);
extern void fotone_foundation_dns_clear(void);

typedef struct {
    GResolver parent;
} CountingResolver;

typedef GResolverClass CountingResolverClass;

static unsigned calls;

G_DEFINE_TYPE(CountingResolver, counting_resolver, G_TYPE_RESOLVER)

static GList *lookup(GResolver *resolver, const char *name, GResolverNameLookupFlags flags,
    GCancellable *cancellable, GError **error)
{
    (void) resolver;
    (void) name;
    (void) cancellable;
    (void) error;
    ++calls;
    GList *list = NULL;
    if (flags != G_RESOLVER_NAME_LOOKUP_FLAGS_IPV6_ONLY)
        list = g_list_append(list, g_inet_address_new_from_string("192.0.2.1"));
    if (flags != G_RESOLVER_NAME_LOOKUP_FLAGS_IPV4_ONLY)
        list = g_list_append(list, g_inet_address_new_from_string("2001:db8::1"));
    return list;
}

static GList *lookup_default(GResolver *resolver, const char *name, GCancellable *cancellable,
    GError **error)
{
    return lookup(resolver, name, G_RESOLVER_NAME_LOOKUP_FLAGS_DEFAULT, cancellable, error);
}

static void counting_resolver_class_init(CountingResolverClass *klass)
{
    klass->lookup_by_name = lookup_default;
    klass->lookup_by_name_with_flags = lookup;
}

static void counting_resolver_init(CountingResolver *resolver)
{
    (void) resolver;
}

static gboolean has_first(GResolver *resolver, GResolverNameLookupFlags flags, const char *want)
{
    GList *list = g_resolver_lookup_by_name_with_flags(resolver, "fixture.test", flags, NULL, NULL);
    if (!list)
        return FALSE;
    g_autofree char *first = g_inet_address_to_string(list->data);
    gboolean same = !strcmp(first, want);
    g_resolver_free_addresses(list);
    return same;
}

int main(void)
{
    g_autoptr(GResolver) inner = g_object_new(counting_resolver_get_type(), NULL);
    g_autoptr(GResolver) resolver = fotone_dns_wrap(inner);
    g_assert_true(has_first(resolver, G_RESOLVER_NAME_LOOKUP_FLAGS_DEFAULT, "192.0.2.1"));
    g_assert_true(has_first(resolver, G_RESOLVER_NAME_LOOKUP_FLAGS_IPV4_ONLY, "192.0.2.1"));
    g_assert_true(has_first(resolver, G_RESOLVER_NAME_LOOKUP_FLAGS_IPV6_ONLY, "2001:db8::1"));
    g_assert_cmpuint(calls, ==, 1);
    fotone_foundation_dns_clear();
    g_assert_true(has_first(resolver, G_RESOLVER_NAME_LOOKUP_FLAGS_IPV6_ONLY, "2001:db8::1"));
    g_assert_cmpuint(calls, ==, 2);
    fotone_foundation_dns_clear();
    return EXIT_SUCCESS;
}
