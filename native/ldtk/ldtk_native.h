#pragma once

extern "C"
{
    int fried_ldtk_convert_assets(const char *assetRoot);
    int fried_ldtk_get_size(int handle);
    void fried_ldtk_copy(int handle, unsigned char *out);
    void fried_ldtk_release(int handle);
}
