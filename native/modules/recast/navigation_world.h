#pragma once

// The navigation3d module's recast backend (see modules.json), which finds paths over a baked navigation mesh with Detour. Meshes are handles, points are three doubles in meters. The same functions are in navigation_stub.cpp for the platforms that do not use the backend, where nothing is loaded and every call fails.
extern "C"
{
    // Reads the bytes of a .navmesh file, which are copied. Returns a handle, or -1 with the error captured.
    int fried_nav_load(const unsigned char *data, int size);
    void fried_nav_destroy(int nav);

    // Writes the points of the straight path, three doubles each and at most maxPoints of them, and returns how many: 0 when an end is too far from the mesh, -1 on error. isPartial is 1 when the path stops short of the target.
    int fried_nav_find_path(int nav, const double *from, const double *to, double *points, int maxPoints, int *isPartial);
    // Writes the point of the mesh closest to the one given. Returns 1, 0 when there is none near it, or -1 on error.
    int fried_nav_nearest(int nav, const double *point, double *out);
    // Walks along the mesh from one point towards another. Returns 1 when an edge of the mesh is in the way, writing where it is met and how far along it is, 0 when the way is clear, writing the target and 1, or -1 on error or when from is off the mesh. out holds four doubles.
    int fried_nav_raycast(int nav, const double *from, const double *to, double *out);
}
