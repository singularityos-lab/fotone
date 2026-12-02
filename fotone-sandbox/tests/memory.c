#include <stdint.h>
#include <stdlib.h>

uint64_t *fotone_test_alloc(size_t count, size_t size)
{
    return calloc(count, size);
}

void fotone_test_free(uint64_t *words)
{
    free(words);
}
