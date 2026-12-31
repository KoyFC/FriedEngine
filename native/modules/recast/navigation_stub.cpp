#include "modules/recast/navigation_world.h"

#include "last_error.h"

namespace
{
    int unavailable()
    {
        fried_set_last_error("navigation3d: recast is not used on this platform");
        return -1;
    }
}

extern "C"
{
    int fried_nav_load(const unsigned char *, int)
    {
        return unavailable();
    }

    void fried_nav_destroy(int)
    {
    }

    int fried_nav_find_path(int, const double *, const double *, double *, int, int *isPartial)
    {
        if (isPartial)
        {
            *isPartial = 0;
        }
        return unavailable();
    }

    int fried_nav_nearest(int, const double *, double *)
    {
        return unavailable();
    }

    int fried_nav_raycast(int, const double *, const double *, double *)
    {
        return unavailable();
    }
}
