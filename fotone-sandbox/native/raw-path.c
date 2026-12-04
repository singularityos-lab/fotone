#include <stdint.h>

#include "foundation/library.h"

fdn_string fotone_sandbox_borrow_path(const uint8_t *data, size_t length)
{
    return fdn_string_static((const char *)data, length);
}
