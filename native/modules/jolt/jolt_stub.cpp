#include "modules/jolt/jolt_world.h"

#include "last_error.h"

namespace
{
    bool s_isReported = false;

    void report()
    {
        if (!s_isReported)
        {
            s_isReported = true;
            fried_set_last_error("physics3d: jolt is not used on this platform");
        }
    }

    void zero(double *out, int count)
    {
        for (int index = 0; index < count; ++index)
        {
            out[index] = 0;
        }
    }
}

int fried_jph_world_create(double, double, double)
{
    report();
    return -1;
}

void fried_jph_world_destroy(int) {}
void fried_jph_world_step(int, double, int) {}

int fried_jph_body_create(int, int, double, double, double, const double *, const double *, const double *)
{
    report();
    return -1;
}

void fried_jph_body_destroy(int) {}
void fried_jph_body_set_shape(int, const double *, const double *) {}
void fried_jph_body_set_transform(int, double, double, double, const double *) {}

void fried_jph_body_get_transform(int, double *out)
{
    zero(out, 12);
}

void fried_jph_body_set_velocity(int, double, double, double, double, double, double) {}

void fried_jph_body_get_velocity(int, double *out)
{
    zero(out, 6);
}

void fried_jph_body_set_options(int, double, int, int, int) {}

int fried_jph_raycast(int, double, double, double, double, double, double, unsigned int, double *)
{
    return -1;
}

int fried_jph_overlap_box(int, double, double, double, double, double, double, unsigned int, int *, int)
{
    return 0;
}

int fried_jph_contact_events(int, int *, int)
{
    return 0;
}
