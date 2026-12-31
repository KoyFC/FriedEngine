#pragma once

#include <cstdint>
#include <string>
#include <vector>

// Makes the navigation mesh of a set of solid shapes with Recast, for fried_import and the editor's player. A game does not link it.
namespace fried_navmesh
{
    // shape: 0 box, 1 sphere, 2 capsule, 3 cylinder, fitted in a box of size as Jolt fits them. The matrix is three rows of four, from the shape's own space, centered on zero, to the world.
    struct Primitive
    {
        int m_shape = 0;
        double m_size[3] = {1, 1, 1};
        double m_matrix[12] = {1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0};
    };

    struct Settings
    {
        double m_agentRadius = 0.4;
        double m_agentHeight = 1.8;
        double m_maxClimb = 0.3;
        double m_maxSlope = 45;
        double m_cellSize = 0.2;
        double m_cellHeight = 0.1;
    };

    uint64_t sourceHash(const std::vector<Primitive> &primitives, const Settings &settings);

    // The bytes of a .navmesh file. Returns false with the reason, and hasNoFloor true when the reason is that nothing can be walked on.
    bool bake(const std::vector<Primitive> &primitives, const Settings &settings, std::vector<unsigned char> *bytes, std::string *error, bool *hasNoFloor = nullptr);
}

extern "C"
{
    // primitives holds 16 doubles each (shape, the size and the matrix), and settings the six of Settings in order. Returns the size of the file, kept until fried_nav_bake_take(), or -1 with the error captured.
    int fried_nav_bake(const double *primitives, int count, const double *settings);
    // Copies the file into destination, which holds its size, and lets it go. A null destination only lets it go.
    void fried_nav_bake_take(unsigned char *destination);
}
