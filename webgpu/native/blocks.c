#include <stddef.h>

void *_NSConcreteMallocBlock[32];
void *_NSConcreteStackBlock[32];
void *_NSConcreteGlobalBlock[32];

void *fotone_webgpu_block_copy(void *);
void fotone_webgpu_block_release(void *);
void fotone_webgpu_block_object_assign(void **, void *, int);
void fotone_webgpu_block_object_dispose(void *, int);

void *fotone_webgpu_malloc_block_class(void)
{
    return _NSConcreteMallocBlock;
}

void *_Block_copy(const void *block)
{
    return fotone_webgpu_block_copy((void *)block);
}

void _Block_release(const void *block)
{
    fotone_webgpu_block_release((void *)block);
}

void _Block_object_assign(void **dst, const void *object, int flags)
{
    fotone_webgpu_block_object_assign(dst, (void *)object, flags);
}

void _Block_object_dispose(const void *object, int flags)
{
    fotone_webgpu_block_object_dispose((void *)object, flags);
}
