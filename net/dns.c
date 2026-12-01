#define _POSIX_C_SOURCE 200809L

#include <gio/gio.h>
#include <stdbool.h>
#include <stdint.h>
#include <string.h>
#include <time.h>

typedef struct {
    const char *data;
    size_t length;
    uint8_t owned;
} fdn_string;

extern bool fotone_foundation_dns_enabled(const fdn_string *);
extern void fotone_foundation_dns_clear(void);
extern uintptr_t fotone_foundation_dns_lookup(const char *, uint32_t);
extern void fotone_foundation_dns_remember(const char *, uint32_t, uintptr_t);

_Static_assert(G_RESOLVER_NAME_LOOKUP_FLAGS_DEFAULT == 0, "Foundation DNS default flag");
_Static_assert(G_RESOLVER_NAME_LOOKUP_FLAGS_IPV4_ONLY == 1, "Foundation DNS IPv4 flag");
_Static_assert(G_RESOLVER_NAME_LOOKUP_FLAGS_IPV6_ONLY == 2, "Foundation DNS IPv6 flag");

typedef struct {
    const char *host;
    uint32_t flags;
} Key;

typedef struct {
    GList *addresses;
    uint64_t expires;
} Entry;

static GMutex mutex;
static GHashTable *cache;

static guint hash_key(gconstpointer data)
{
    const Key *key = data;
    return g_str_hash(key->host) ^ key->flags;
}

static gboolean same_key(gconstpointer first, gconstpointer second)
{
    const Key *a = first, *b = second;
    return a->flags == b->flags && g_str_equal(a->host, b->host);
}

static void free_key(gpointer data)
{
    Key *key = data;
    g_free((char *) key->host);
    g_free(key);
}

static void free_entry(gpointer data)
{
    Entry *entry = data;
    g_resolver_free_addresses(entry->addresses);
    g_free(entry);
}

static gpointer ref_address(gconstpointer address, gpointer data)
{
    (void) data;
    return g_object_ref((gpointer) address);
}

uintptr_t fotone_dns_copy_addresses(uintptr_t list)
{
    return (uintptr_t) g_list_copy_deep((GList *) list, ref_address, NULL);
}

void fotone_dns_lock(void)
{
    g_mutex_lock(&mutex);
}

void fotone_dns_unlock(void)
{
    g_mutex_unlock(&mutex);
}

void fotone_dns_clear_locked(void)
{
    if (cache)
        g_hash_table_remove_all(cache);
}

size_t fotone_dns_cache_count(void)
{
    return cache ? g_hash_table_size(cache) : 0;
}

uint64_t fotone_dns_clock(void)
{
    struct timespec time = { 0 };
    clock_gettime(CLOCK_MONOTONIC, &time);
    return (uint64_t) time.tv_sec * 1000000000 + time.tv_nsec;
}

uintptr_t fotone_dns_cache_find(const char *host, uint32_t flags, uint64_t *expires)
{
    const Key key = { host, flags };
    const Entry *entry = cache ? g_hash_table_lookup(cache, &key) : NULL;
    if (!entry)
        return 0;
    *expires = entry->expires;
    return (uintptr_t) entry->addresses;
}

void fotone_dns_cache_store(const char *host, uint32_t flags, uintptr_t list, uint64_t expires)
{
    if (!cache)
        cache = g_hash_table_new_full(hash_key, same_key, free_key, free_entry);
    Key *key = g_new(Key, 1);
    *key = (Key){ g_strdup(host), flags };
    Entry *entry = g_new(Entry, 1);
    *entry = (Entry){ (GList *) fotone_dns_copy_addresses(list), expires };
    g_hash_table_replace(cache, key, entry);
}

uintptr_t fotone_dns_family(uintptr_t list, uint32_t flags)
{
    GSocketFamily family = flags == G_RESOLVER_NAME_LOOKUP_FLAGS_IPV4_ONLY
        ? G_SOCKET_FAMILY_IPV4 : G_SOCKET_FAMILY_IPV6;
    GList *out = NULL;
    for (GList *node = (GList *) list; node; node = node->next) {
        if (g_inet_address_get_family(node->data) == family)
            out = g_list_prepend(out, node->data);
    }
    return (uintptr_t) g_list_reverse(out);
}

void fotone_dns_free_nodes(uintptr_t list)
{
    g_list_free((GList *) list);
}

typedef struct {
    GResolver parent;
    GResolver *inner;
} FotoneResolver;

typedef GResolverClass FotoneResolverClass;

G_DEFINE_TYPE(FotoneResolver, fotone_resolver, G_TYPE_RESOLVER)

typedef struct {
    GTask *task;
    char *host;
    GResolverNameLookupFlags flags;
} Pending;

static GResolver *inner_of(GResolver *resolver)
{
    return ((FotoneResolver *) resolver)->inner;
}

static void free_addresses(gpointer list)
{
    g_resolver_free_addresses(list);
}

static GList *by_name_flags(GResolver *resolver, const char *host, GResolverNameLookupFlags flags,
    GCancellable *cancellable, GError **error)
{
    GList *hit = (GList *) fotone_foundation_dns_lookup(host, flags);
    if (hit)
        return hit;
    GList *list = g_resolver_lookup_by_name_with_flags(inner_of(resolver), host, flags,
        cancellable, error);
    fotone_foundation_dns_remember(host, flags, (uintptr_t) list);
    return list;
}

static GList *by_name(GResolver *resolver, const char *host, GCancellable *cancellable,
    GError **error)
{
    return by_name_flags(resolver, host, G_RESOLVER_NAME_LOOKUP_FLAGS_DEFAULT, cancellable, error);
}

static void resolved(GObject *source, GAsyncResult *result, gpointer data)
{
    Pending *pending = data;
    GError *error = NULL;
    GList *list = g_resolver_lookup_by_name_with_flags_finish(G_RESOLVER(source), result, &error);
    if (error) {
        g_task_return_error(pending->task, error);
    } else {
        fotone_foundation_dns_remember(pending->host, pending->flags, (uintptr_t) list);
        g_task_return_pointer(pending->task, list, free_addresses);
    }
    g_object_unref(pending->task);
    g_free(pending->host);
    g_free(pending);
}

static void by_name_flags_async(GResolver *resolver, const char *host,
    GResolverNameLookupFlags flags, GCancellable *cancellable, GAsyncReadyCallback callback,
    gpointer data)
{
    GTask *task = g_task_new(resolver, cancellable, callback, data);
    GList *hit = (GList *) fotone_foundation_dns_lookup(host, flags);
    if (hit) {
        g_task_return_pointer(task, hit, free_addresses);
        g_object_unref(task);
        return;
    }
    Pending *pending = g_try_new(Pending, 1);
    if (!pending) {
        g_task_return_new_error(task, G_IO_ERROR, G_IO_ERROR_FAILED, "out of memory");
        g_object_unref(task);
        return;
    }
    *pending = (Pending){ task, g_strdup(host), flags };
    g_resolver_lookup_by_name_with_flags_async(inner_of(resolver), host, flags, cancellable,
        resolved, pending);
}

static void by_name_async(GResolver *resolver, const char *host, GCancellable *cancellable,
    GAsyncReadyCallback callback, gpointer data)
{
    by_name_flags_async(resolver, host, G_RESOLVER_NAME_LOOKUP_FLAGS_DEFAULT, cancellable,
        callback, data);
}

static GList *by_name_finish(GResolver *resolver, GAsyncResult *result, GError **error)
{
    (void) resolver;
    return g_task_propagate_pointer(G_TASK(result), error);
}

static char *by_address(GResolver *resolver, GInetAddress *address, GCancellable *cancellable,
    GError **error)
{
    return g_resolver_lookup_by_address(inner_of(resolver), address, cancellable, error);
}

static void by_address_async(GResolver *resolver, GInetAddress *address, GCancellable *cancellable,
    GAsyncReadyCallback callback, gpointer data)
{
    g_resolver_lookup_by_address_async(inner_of(resolver), address, cancellable, callback, data);
}

static char *by_address_finish(GResolver *resolver, GAsyncResult *result, GError **error)
{
    return g_resolver_lookup_by_address_finish(inner_of(resolver), result, error);
}

static GList *service(GResolver *resolver, const char *name, GCancellable *cancellable,
    GError **error)
{
    GResolver *inner = inner_of(resolver);
    return G_RESOLVER_GET_CLASS(inner)->lookup_service(inner, name, cancellable, error);
}

static void service_async(GResolver *resolver, const char *name, GCancellable *cancellable,
    GAsyncReadyCallback callback, gpointer data)
{
    GResolver *inner = inner_of(resolver);
    G_RESOLVER_GET_CLASS(inner)->lookup_service_async(inner, name, cancellable, callback, data);
}

static GList *service_finish(GResolver *resolver, GAsyncResult *result, GError **error)
{
    return g_resolver_lookup_service_finish(inner_of(resolver), result, error);
}

static GList *records(GResolver *resolver, const char *name, GResolverRecordType kind,
    GCancellable *cancellable, GError **error)
{
    return g_resolver_lookup_records(inner_of(resolver), name, kind, cancellable, error);
}

static void records_async(GResolver *resolver, const char *name, GResolverRecordType kind,
    GCancellable *cancellable, GAsyncReadyCallback callback, gpointer data)
{
    g_resolver_lookup_records_async(inner_of(resolver), name, kind, cancellable, callback, data);
}

static GList *records_finish(GResolver *resolver, GAsyncResult *result, GError **error)
{
    return g_resolver_lookup_records_finish(inner_of(resolver), result, error);
}

static void finalize(GObject *object)
{
    FotoneResolver *resolver = (FotoneResolver *) object;
    g_clear_object(&resolver->inner);
    G_OBJECT_CLASS(fotone_resolver_parent_class)->finalize(object);
}

static void fotone_resolver_class_init(FotoneResolverClass *klass)
{
    G_OBJECT_CLASS(klass)->finalize = finalize;
    klass->lookup_by_name = by_name;
    klass->lookup_by_name_async = by_name_async;
    klass->lookup_by_name_finish = by_name_finish;
    klass->lookup_by_name_with_flags = by_name_flags;
    klass->lookup_by_name_with_flags_async = by_name_flags_async;
    klass->lookup_by_name_with_flags_finish = by_name_finish;
    klass->lookup_by_address = by_address;
    klass->lookup_by_address_async = by_address_async;
    klass->lookup_by_address_finish = by_address_finish;
    klass->lookup_service = service;
    klass->lookup_service_async = service_async;
    klass->lookup_service_finish = service_finish;
    klass->lookup_records = records;
    klass->lookup_records_async = records_async;
    klass->lookup_records_finish = records_finish;
}

static void fotone_resolver_init(FotoneResolver *resolver)
{
    (void) resolver;
}

GResolver *fotone_dns_wrap(GResolver *inner)
{
    FotoneResolver *resolver = g_object_new(fotone_resolver_get_type(), NULL);
    resolver->inner = g_object_ref(inner);
    return G_RESOLVER(resolver);
}

static void network_changed(GNetworkMonitor *monitor, gboolean available, gpointer data)
{
    (void) monitor;
    (void) available;
    (void) data;
    fotone_foundation_dns_clear();
}

__attribute__((visibility("default"))) void fotone_dns_install(void)
{
    static gsize installed;
    if (!g_once_init_enter(&installed))
        return;

    const char *disabled = g_getenv("FOTONE_DNS_CACHE");
    const fdn_string configured = disabled ? (fdn_string){ disabled, strlen(disabled), 0 }
        : (fdn_string){ "", 0, 0 };
    if (fotone_foundation_dns_enabled(&configured)) {
        GResolver *inner = g_resolver_get_default();
        GResolver *resolver = fotone_dns_wrap(inner);
        g_resolver_set_default(resolver);
        g_object_unref(resolver);
        g_object_unref(inner);
        g_signal_connect(g_network_monitor_get_default(), "network-changed",
            G_CALLBACK(network_changed), NULL);
    }
    g_once_init_leave(&installed, 1);
}
