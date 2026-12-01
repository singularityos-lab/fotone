#define _GNU_SOURCE
#include <fcntl.h>
#include <stdint.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <unistd.h>

#include <foundation/runtime_core.h>

int fotone_memory_proc_open(int maps)
{
    return open(maps ? "/proc/self/maps" : "/proc/pressure/memory", O_RDONLY | O_CLOEXEC);
}

uint8_t *fotone_memory_buffer(size_t capacity)
{
    return malloc(capacity);
}

fdn_string fotone_memory_span(const uint8_t *buffer, size_t count)
{
    return fdn_string_static((const char *)buffer, count);
}

int fotone_memory_madvise(size_t start, size_t count)
{
    return madvise((void *)(uintptr_t)start, count, MADV_PAGEOUT);
}
