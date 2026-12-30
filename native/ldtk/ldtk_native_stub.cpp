#include "ldtk/ldtk_native.h"

#include "last_error.h"

int fried_ldtk_convert_assets(const char *)
{
    fried_set_last_error("This platform loads only levels that were imported");
    return -1;
}

int fried_ldtk_get_size(int)
{
    return -1;
}

void fried_ldtk_copy(int, unsigned char *)
{
}

void fried_ldtk_release(int)
{
}
