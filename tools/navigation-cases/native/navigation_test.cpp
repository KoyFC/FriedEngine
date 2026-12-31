// Run by NavigationCasesTest.hx. With no arguments it checks the bake and the queries; "query <file> <from xyz> <to xyz>" prints the path over a .navmesh.
#include "modules/recast/navigation_world.h"
#include "modules/recast/navmesh_bake.h"
#include "modules/recast/navmesh_format.h"

#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <iterator>
#include <string>
#include <vector>

// The engine's last_error.cpp needs SDL.
static std::string s_error;
extern "C" const char *fried_last_error()
{
    return s_error.c_str();
}
void fried_set_last_error(const char *message)
{
    s_error = message ? message : "";
}

using fried_navmesh::Primitive;
using Bytes = std::vector<unsigned char>;

static int s_checks = 0, s_failures = 0;

static void check(bool isRight, const char *what)
{
    ++s_checks;
    if (!isRight)
    {
        ++s_failures;
        std::printf("failed: %s (%s)\n", what, s_error.c_str());
    }
}

static Primitive box(double x, double y, double z, double sizeX, double sizeY, double sizeZ)
{
    Primitive primitive;
    primitive.m_size[0] = sizeX;
    primitive.m_size[1] = sizeY;
    primitive.m_size[2] = sizeZ;
    primitive.m_matrix[3] = x;
    primitive.m_matrix[7] = y;
    primitive.m_matrix[11] = z;
    return primitive;
}

static Bytes baked(const std::vector<Primitive> &primitives)
{
    Bytes bytes;
    std::string error;
    if (!fried_navmesh::bake(primitives, fried_navmesh::Settings(), &bytes, &error))
    {
        std::printf("bake: %s\n", error.c_str());
    }
    return bytes;
}

static int load(const Bytes &bytes)
{
    return fried_nav_load(bytes.data(), (int)bytes.size());
}

struct Path
{
    int m_count = 0;
    int m_isPartial = 0;
    double m_points[64 * 3] = {};
    double m_length = 0;
    double m_widest = 0;

    double at(int point, int axis) const
    {
        return m_points[point * 3 + axis];
    }
};

static Path path(int nav, const double (&from)[3], const double (&to)[3])
{
    Path found;
    found.m_count = fried_nav_find_path(nav, from, to, found.m_points, 64, &found.m_isPartial);
    for (int point = 0; point < found.m_count; ++point)
    {
        found.m_widest = std::max(found.m_widest, std::fabs(found.at(point, 2)));
        if (point > 0)
        {
            found.m_length += std::hypot(found.at(point, 0) - found.at(point - 1, 0), found.at(point, 2) - found.at(point - 1, 2));
        }
    }
    return found;
}

static void run()
{
    // A floor from -10 to 10 with a wall across it that leaves a way round at the ends.
    const std::vector<Primitive> level = {box(0, -0.5, 0, 20, 1, 20), box(0, 1.5, 0, 1, 3, 12)};
    const Bytes bytes = baked(level);
    check(!bytes.empty() && bytes == baked(level), "the same input gives the same bytes");
    const int nav = load(bytes);
    check(nav >= 0, "a baked mesh loads");
    const double left[3] = {-5, 0, 0}, right[3] = {5, 0, 0};
    const Path around = path(nav, left, right);
    check(around.m_count > 2 && !around.m_isPartial && around.m_widest > 6 && around.m_length > 15, "the path goes round the wall");

    double out[4];
    check(fried_nav_raycast(nav, left, right, out) == 1 && out[0] < -0.5 && out[3] < 1, "the wall blocks a ray");
    const double near[3] = {-5, 0, 5};
    check(fried_nav_raycast(nav, left, near, out) == 0 && out[3] == 1, "a clear ray reaches its target");
    const double above[3] = {-5, 1, 3};
    check(fried_nav_nearest(nav, above, out) == 1 && std::fabs(out[1]) < 0.2, "the nearest point is on the floor");
    const double nowhere[3] = {500, 0, 0};
    check(fried_nav_nearest(nav, nowhere, out) == 0 && path(nav, left, nowhere).m_count == 0, "nothing is found far from the mesh");
    const double beside[3] = {18, 0, 0};
    check(fried_nav_nearest(nav, beside, out) == 0, "nothing is found beside the mesh beyond reach");
    double one[3];
    int isPartial = 0;
    check(fried_nav_find_path(nav, left, right, one, 1, &isPartial) == 1 && isPartial == 1, "a path cut short is partial");
    fried_nav_destroy(nav);
    check(fried_nav_nearest(nav, above, out) == -1, "a destroyed mesh is gone");

    std::vector<Primitive> island = level;
    island.push_back(box(16, -0.5, 0, 6, 1, 6));
    const int apart = load(baked(island));
    const double there[3] = {16, 0, 0};
    const Path partial = path(apart, left, there);
    check(partial.m_count > 0 && partial.m_isPartial == 1 && partial.at(partial.m_count - 1, 0) < 11, "an isolated target gives a partial path");
    fried_nav_destroy(apart);

    const int solid = load(baked({box(0, -0.5, 0, 20, 1, 20), box(0, 2, 0, 4, 4, 4)}));
    const double inside[3] = {0, 0, 0};
    check(solid >= 0 && fried_nav_nearest(solid, inside, out) == 0, "no floor inside a solid");
    fried_nav_destroy(solid);

    Primitive mirrored = box(0, -0.5, 0, 10, 1, 10);
    mirrored.m_matrix[0] = -1;
    check(baked({mirrored}).size() > sizeof(fried_navmesh::Header), "a mirrored floor is still a floor");
    for (int shape = 1; shape <= 3; ++shape)
    {
        Primitive round = box(0, 1, 0, 2, 2, 2);
        round.m_shape = shape;
        check(!baked({box(0, -0.5, 0, 10, 1, 10), round}).empty(), "round shapes bake");
    }

    Bytes unused;
    std::string error;
    bool hasNoFloor = false;
    check(!fried_navmesh::bake({}, fried_navmesh::Settings(), &unused, &error, &hasNoFloor) && hasNoFloor, "nothing has no floor");
    check(!fried_navmesh::bake({box(0, 0, 0, 100000, 1, 100000)}, fried_navmesh::Settings(), &unused, &error) && error.find("cells") != std::string::npos,
          "a huge level is refused");
    fried_navmesh::Settings broken;
    broken.m_cellSize = 0;
    check(!fried_navmesh::bake(level, broken, &unused, &error), "a cell size of zero is refused");

    bool isRefused = true;
    for (size_t length = 0; length < bytes.size(); length += 7)
    {
        isRefused = isRefused && fried_nav_load(bytes.data(), (int)length) < 0;
    }
    check(isRefused, "a cut file is refused");
    for (size_t byte : {size_t(0), size_t(4), size_t(8), size_t(12), sizeof(fried_navmesh::Header) + 40})
    {
        Bytes damaged = bytes;
        damaged[byte] ^= 0x55;
        check(load(damaged) < 0, "a damaged file is refused");
    }
    // Damage with a right checksum, which only the checks of the tile stand against. Loading may work, and nothing may crash.
    std::srand(1);
    for (int round = 0; round < 20000; ++round)
    {
        Bytes damaged = bytes;
        const size_t start = sizeof(fried_navmesh::Header);
        for (int change = 0; change <= round % 4; ++change)
        {
            const size_t at = round % 2 ? (size_t)std::rand() % 100 : (size_t)std::rand() % (damaged.size() - start);
            damaged[start + at] = (unsigned char)std::rand();
        }
        const uint32_t checksum = (uint32_t)fried_navmesh::hashBytes(damaged.data() + start, damaged.size() - start);
        std::memcpy(damaged.data() + offsetof(fried_navmesh::Header, m_checksum), &checksum, sizeof(checksum));
        const int loaded = load(damaged);
        if (loaded >= 0)
        {
            path(loaded, left, right);
            fried_nav_raycast(loaded, left, right, out);
            fried_nav_destroy(loaded);
        }
    }
    check(true, "damaged tiles do not crash");

    const double flat[16] = {0, 10, 1, 10, 1, 0, 0, 0, 0, 1, 0, -0.5, 0, 0, 1, 0};
    const double settings[6] = {0.4, 1.8, 0.3, 45, 0.2, 0.1};
    const int size = fried_nav_bake(flat, 1, settings);
    Bytes live((size_t)std::max(size, 0));
    fried_nav_bake_take(live.data());
    check(size > 0 && live == baked({box(0, -0.5, 0, 10, 1, 10)}), "the C bake gives the same file");
}

static double randomIn(double low, double high)
{
    return low + (high - low) * (std::rand() / (double)RAND_MAX);
}

// Untidy levels, whose every mesh the loader has to accept.
static void runRandomLevels()
{
    std::srand(2);
    int bakedCount = 0, loadedCount = 0;
    for (int level = 0; level < 40; ++level)
    {
        std::vector<Primitive> shapes = {box(0, -0.5, 0, 30, 1, 30)};
        const int count = 50 + std::rand() % 150;
        for (int index = 0; index < count; ++index)
        {
            Primitive shape = box(randomIn(-15, 15), randomIn(-0.5, 2), randomIn(-15, 15), randomIn(0.1, 3), randomIn(0.1, 2), randomIn(0.1, 3));
            shape.m_shape = std::rand() % 4;
            const double x = randomIn(0, 6.3), y = randomIn(0, 6.3), z = randomIn(0, 0.5);
            const double turn[9] = {std::cos(y) * std::cos(z) + std::sin(y) * std::sin(x) * std::sin(z), std::sin(y) * std::sin(x) * std::cos(z) - std::cos(y) * std::sin(z), std::sin(y) * std::cos(x),
                                    std::cos(x) * std::sin(z), std::cos(x) * std::cos(z), -std::sin(x),
                                    std::cos(y) * std::sin(x) * std::sin(z) - std::sin(y) * std::cos(z), std::sin(y) * std::sin(z) + std::cos(y) * std::sin(x) * std::cos(z), std::cos(y) * std::cos(x)};
            for (int row = 0; row < 3; ++row)
            {
                for (int column = 0; column < 3; ++column)
                {
                    shape.m_matrix[row * 4 + column] = level % 2 || index % 2 ? turn[row * 3 + column] : shape.m_matrix[row * 4 + column];
                }
            }
            shapes.push_back(shape);
        }
        Bytes bytes;
        std::string error;
        fried_navmesh::Settings settings;
        settings.m_cellSize = level % 3 ? 0.2 : 0.35;
        settings.m_agentRadius = level % 5 ? 0.4 : 0.0;
        if (!fried_navmesh::bake(shapes, settings, &bytes, &error))
        {
            continue;
        }
        ++bakedCount;
        const int nav = load(bytes);
        if (nav >= 0)
        {
            ++loadedCount;
            const double from[3] = {randomIn(-10, 10), 0, randomIn(-10, 10)}, to[3] = {randomIn(-10, 10), 0, randomIn(-10, 10)};
            path(nav, from, to);
            fried_nav_destroy(nav);
        }
    }
    check(bakedCount > 30 && loadedCount == bakedCount, "every baked mesh loads");
    std::printf("%d random levels baked, %d loaded\n", bakedCount, loadedCount);
}

// A floor with a ramp up to a deck: walkable when the ramp is gentler than maxSlope.
static bool reachesDeck(double degrees)
{
    const double angle = degrees * 3.14159265358979 / 180, length = 3 / std::sin(angle), run = length * std::cos(angle);
    Primitive ramp = box(run / 2, 1.5 - 0.1 * std::cos(angle), 0, length, 0.2, 4);
    ramp.m_matrix[0] = std::cos(angle);
    ramp.m_matrix[1] = -std::sin(angle);
    ramp.m_matrix[4] = std::sin(angle);
    ramp.m_matrix[5] = std::cos(angle);
    ramp.m_matrix[3] += 0.1 * std::sin(angle);
    const int nav = load(baked({box(-5, -0.5, 0, 10, 1, 10), ramp, box(run + 3, 2.5, 0, 6, 1, 4)}));
    const double from[3] = {-5, 0, 0}, to[3] = {run + 3, 3, 0};
    const Path found = path(nav, from, to);
    fried_nav_destroy(nav);
    return found.m_count > 0 && !found.m_isPartial;
}

int main(int argc, char **argv)
{
    if (argc == 9 && std::string(argv[1]) == "query")
    {
        std::ifstream stream(argv[2], std::ios::binary);
        const Bytes bytes((std::istreambuf_iterator<char>(stream)), std::istreambuf_iterator<char>());
        const int nav = load(bytes);
        if (nav < 0)
        {
            std::printf("%s\n", s_error.c_str());
            return 1;
        }
        double from[3], to[3];
        for (int axis = 0; axis < 3; ++axis)
        {
            from[axis] = std::atof(argv[3 + axis]);
            to[axis] = std::atof(argv[6 + axis]);
        }
        const Path found = path(nav, from, to);
        std::printf("%s", found.m_count == 0 ? "none" : found.m_isPartial ? "partial" : "whole");
        for (int point = 0; point < found.m_count; ++point)
        {
            std::printf(" %.1f,%.1f,%.1f", found.at(point, 0) + 0.0, found.at(point, 1) + 0.0, found.at(point, 2) + 0.0);
        }
        std::printf("\n");
        return 0;
    }
    run();
    check(reachesDeck(30), "a ramp under maxSlope is walked");
    check(!reachesDeck(60), "a ramp over maxSlope is not");
    runRandomLevels();
    std::printf("%d native checks, %d failed\n", s_checks, s_failures);
    return s_failures == 0 ? 0 : 1;
}
