#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

extern void *fotone_foundation_dns_lookup(const char *, uint32_t);
extern void fotone_foundation_dns_remember(const char *, uint32_t, void *);
extern void fotone_foundation_dns_clear(void);

static unsigned depth, clears, stores, freed;
static size_t count;
static uint64_t now, expires[3];
static void *addresses[3];
static bool invalid;

void fotone_dns_lock(void)
{
    if (depth++)
        invalid = true;
}

void fotone_dns_unlock(void)
{
    if (depth-- != 1)
        invalid = true;
}

void fotone_dns_clear_locked(void)
{
    if (depth != 1)
        invalid = true;
    ++clears;
    count = 0;
    memset(addresses, 0, sizeof(addresses));
}

size_t fotone_dns_cache_count(void)
{
    return count;
}

uint64_t fotone_dns_clock(void)
{
    return now;
}

void *fotone_dns_cache_find(const char *host, uint32_t flags, uint64_t *expiry)
{
    if (strcmp(host, "unit.test") || depth != 1 || flags > 2)
        return 0;
    *expiry = expires[flags];
    return addresses[flags];
}

void fotone_dns_cache_store(const char *host, uint32_t flags, void *list, uint64_t expiry)
{
    if (strcmp(host, "unit.test") || depth != 1 || flags > 2) {
        invalid = true;
        return;
    }
    ++stores;
    ++count;
    addresses[flags] = list;
    expires[flags] = expiry;
}

void *fotone_dns_copy_addresses(void *list)
{
    if (depth != 1)
        invalid = true;
    return (void *)((uintptr_t)list + 10);
}

void *fotone_dns_family(void *list, uint32_t flags)
{
    return flags == 1 ? (void *)((uintptr_t)list + 1) : NULL;
}

void fotone_dns_free_nodes(void *list)
{
    freed += list == (void *)(uintptr_t)101;
}

bool fotone_dns_test_policy(void)
{
    depth = clears = stores = freed = 0;
    invalid = false;
    count = 509;
    now = 100;
    memset(addresses, 0, sizeof(addresses));
    fotone_foundation_dns_remember("unit.test", 0, 0);
    if (stores)
        return false;
    fotone_foundation_dns_remember("unit.test", 0, (void *)(uintptr_t)100);
    if (clears || stores != 2 || freed != 1
        || fotone_foundation_dns_lookup("unit.test", 0) != (void *)(uintptr_t)110
        || fotone_foundation_dns_lookup("unit.test", 1) != (void *)(uintptr_t)111
        || fotone_foundation_dns_lookup("unit.test", 2) != 0)
        return false;
    now += 60000000000;
    if (fotone_foundation_dns_lookup("unit.test", 0) != 0)
        return false;
    fotone_foundation_dns_remember("unit.test", 2, (void *)(uintptr_t)102);
    if (clears != 1 || stores != 3 || fotone_foundation_dns_lookup("unit.test", 2) != (void *)(uintptr_t)112)
        return false;
    fotone_foundation_dns_clear();
    return clears == 2 && !invalid && depth == 0;
}
