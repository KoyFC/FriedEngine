#include "modules/recast/navmesh_bake.h"

#include "modules/recast/navmesh_format.h"
#ifndef FRIED_NAV_NO_C_API
#include "last_error.h"
#endif

#include <DetourAlloc.h>
#include <DetourNavMesh.h>
#include <DetourNavMeshBuilder.h>
#include <Recast.h>

#include <algorithm>
#include <cmath>
#include <cstring>
#include <memory>

namespace fried_navmesh
{
    namespace
    {
        constexpr double c_pi = 3.14159265358979323846;
        constexpr int c_segments = 16;
        constexpr int c_rings = 4;
        // Jolt's, which no side of a shape goes under.
        constexpr double c_minimumSize = 0.001;
        constexpr double c_maxCells = 4000000;
        constexpr double c_maxSide = 32000;
        constexpr double c_maxHeightCells = RC_SPAN_MAX_HEIGHT - 1;
        constexpr double c_maxRadiusCells = 255;
        constexpr double c_rounding = 1e-6;

        struct Mesh
        {
            std::vector<float> m_verts;
            std::vector<int> m_tris;
        };

        // A shape made by turning a profile of (radius, height) points, listed from the bottom up, around the y axis.
        void lathe(const std::vector<std::pair<double, double>> &profile, Mesh *mesh)
        {
            for (const auto &[radius, height] : profile)
            {
                for (int segment = 0; segment < c_segments; ++segment)
                {
                    const double angle = 2 * c_pi * segment / c_segments;
                    mesh->m_verts.push_back((float)(radius * std::cos(angle)));
                    mesh->m_verts.push_back((float)height);
                    mesh->m_verts.push_back((float)(radius * std::sin(angle)));
                }
            }
            for (int ring = 0; ring + 1 < (int)profile.size(); ++ring)
            {
                for (int segment = 0; segment < c_segments; ++segment)
                {
                    const int low = ring * c_segments + segment;
                    const int lowNext = ring * c_segments + (segment + 1) % c_segments;
                    mesh->m_tris.insert(mesh->m_tris.end(), {low, low + c_segments, lowNext, lowNext, low + c_segments, lowNext + c_segments});
                }
            }
        }

        Mesh meshOf(const Primitive &primitive)
        {
            const double sizeX = std::max(c_minimumSize, primitive.m_size[0]);
            const double sizeY = std::max(c_minimumSize, primitive.m_size[1]);
            const double sizeZ = std::max(c_minimumSize, primitive.m_size[2]);
            const double sideRadius = std::min(sizeX, sizeZ) * 0.5;
            Mesh mesh;
            if (primitive.m_shape == 1 || primitive.m_shape == 2)
            {
                const double radius = primitive.m_shape == 1 ? std::min(sideRadius, sizeY * 0.5) : sideRadius;
                const double half = primitive.m_shape == 1 ? 0.0 : std::max(0.0, sizeY * 0.5 - sideRadius);
                std::vector<std::pair<double, double>> profile;
                for (int side : {-1, 1})
                {
                    for (int ring = 0; ring <= c_rings; ++ring)
                    {
                        const double angle = c_pi * 0.5 * (side < 0 ? ring - c_rings : ring) / c_rings;
                        profile.emplace_back(radius * std::cos(angle), side * half + radius * std::sin(angle));
                    }
                }
                lathe(profile, &mesh);
            }
            else if (primitive.m_shape == 3)
            {
                lathe({{0, -sizeY * 0.5}, {sideRadius, -sizeY * 0.5}, {sideRadius, sizeY * 0.5}, {0, sizeY * 0.5}}, &mesh);
            }
            else
            {
                for (int corner = 0; corner < 8; ++corner)
                {
                    mesh.m_verts.push_back((float)((corner & 1 ? 0.5 : -0.5) * sizeX));
                    mesh.m_verts.push_back((float)((corner & 2 ? 0.5 : -0.5) * sizeY));
                    mesh.m_verts.push_back((float)((corner & 4 ? 0.5 : -0.5) * sizeZ));
                }
                mesh.m_tris = {2, 6, 3, 3, 6, 7, 0, 1, 4, 1, 5, 4, 1, 3, 5, 3, 7, 5,
                               0, 4, 2, 2, 4, 6, 4, 5, 6, 5, 7, 6, 0, 2, 1, 1, 2, 3};
            }

            const double *m = primitive.m_matrix;
            for (size_t index = 0; index < mesh.m_verts.size(); index += 3)
            {
                const double x = mesh.m_verts[index], y = mesh.m_verts[index + 1], z = mesh.m_verts[index + 2];
                for (int row = 0; row < 3; ++row)
                {
                    mesh.m_verts[index + row] = (float)(m[row * 4] * x + m[row * 4 + 1] * y + m[row * 4 + 2] * z + m[row * 4 + 3]);
                }
            }
            // A mirroring matrix turns the triangles inside out.
            const double determinant = m[0] * (m[5] * m[10] - m[6] * m[9]) - m[1] * (m[4] * m[10] - m[6] * m[8]) + m[2] * (m[4] * m[9] - m[5] * m[8]);
            if (determinant < 0)
            {
                for (size_t index = 0; index < mesh.m_tris.size(); index += 3)
                {
                    std::swap(mesh.m_tris[index + 1], mesh.m_tris[index + 2]);
                }
            }
            return mesh;
        }

        class Context : public rcContext
        {
        public:
            std::string m_error;

        protected:
            void doLog(const rcLogCategory category, const char *message, const int length) override
            {
                if (category == RC_LOG_ERROR && m_error.empty())
                {
                    m_error.assign(message, (size_t)length);
                }
            }
        };

        template <typename T, void (*Free)(T *)>
        struct Freer
        {
            void operator()(T *object) const
            {
                Free(object);
            }
        };
        using Heightfield = std::unique_ptr<rcHeightfield, Freer<rcHeightfield, rcFreeHeightField>>;
        using Compact = std::unique_ptr<rcCompactHeightfield, Freer<rcCompactHeightfield, rcFreeCompactHeightfield>>;
        using Contours = std::unique_ptr<rcContourSet, Freer<rcContourSet, rcFreeContourSet>>;
        using PolyMesh = std::unique_ptr<rcPolyMesh, Freer<rcPolyMesh, rcFreePolyMesh>>;
        using Detail = std::unique_ptr<rcPolyMeshDetail, Freer<rcPolyMeshDetail, rcFreePolyMeshDetail>>;

        // Recast rasterizes surfaces only, which would leave floor to walk on inside a big enough solid. Every shape is convex, so each column is filled from its lowest surface to its highest.
        bool rasterizeSolid(Context *context, const Mesh &mesh, rcHeightfield *field, double walkableSlope, int climb)
        {
            float bmin[3], bmax[3];
            rcCalcBounds(mesh.m_verts.data(), (int)mesh.m_verts.size() / 3, bmin, bmax);
            const int firstX = rcClamp((int)std::floor((bmin[0] - field->bmin[0]) / field->cs) - 1, 0, field->width - 1);
            const int firstZ = rcClamp((int)std::floor((bmin[2] - field->bmin[2]) / field->cs) - 1, 0, field->height - 1);
            const int lastX = rcClamp((int)std::floor((bmax[0] - field->bmin[0]) / field->cs) + 1, 0, field->width - 1);
            const int lastZ = rcClamp((int)std::floor((bmax[2] - field->bmin[2]) / field->cs) + 1, 0, field->height - 1);
            const float partMin[3] = {field->bmin[0] + firstX * field->cs, field->bmin[1], field->bmin[2] + firstZ * field->cs};
            const float partMax[3] = {field->bmin[0] + (lastX + 1) * field->cs, field->bmax[1], field->bmin[2] + (lastZ + 1) * field->cs};

            Heightfield part(rcAllocHeightfield());
            if (!part || !rcCreateHeightfield(context, *part, lastX - firstX + 1, lastZ - firstZ + 1, partMin, partMax, field->cs, field->ch))
            {
                return false;
            }
            const int triangleCount = (int)mesh.m_tris.size() / 3;
            std::vector<unsigned char> areas((size_t)triangleCount, RC_NULL_AREA);
            rcMarkWalkableTriangles(context, (float)walkableSlope, mesh.m_verts.data(), (int)mesh.m_verts.size() / 3, mesh.m_tris.data(),
                                    triangleCount, areas.data());
            if (!rcRasterizeTriangles(context, mesh.m_verts.data(), (int)mesh.m_verts.size() / 3, mesh.m_tris.data(), areas.data(), triangleCount,
                                      *part, climb))
            {
                return false;
            }
            for (int z = 0; z < part->height; ++z)
            {
                for (int x = 0; x < part->width; ++x)
                {
                    const rcSpan *span = part->spans[x + z * part->width];
                    if (!span)
                    {
                        continue;
                    }
                    const unsigned short bottom = (unsigned short)span->smin;
                    while (span->next)
                    {
                        span = span->next;
                    }
                    if (!rcAddSpan(context, *field, firstX + x, firstZ + z, bottom, (unsigned short)span->smax, (unsigned char)span->area, climb))
                    {
                        return false;
                    }
                }
            }
            return true;
        }

        bool fail(std::string *error, const std::string &message)
        {
            *error = message;
            return false;
        }

        bool isWithin(double value, double low, double high)
        {
            return value >= low && value <= high;
        }
    }

    uint64_t sourceHash(const std::vector<Primitive> &primitives, const Settings &settings)
    {
        uint64_t hash = hashBytes(&c_version, sizeof(c_version));
        hash = hashBytes(&settings, sizeof(settings), hash);
        for (const Primitive &primitive : primitives)
        {
            hash = hashBytes(&primitive.m_shape, sizeof(primitive.m_shape), hash);
            hash = hashBytes(primitive.m_size, sizeof(primitive.m_size), hash);
            for (double value : primitive.m_matrix)
            {
                // Without the sign of a zero, which shapes nothing and which the importer and the engine can come to differ in.
                const double unsignedZero = value + 0.0;
                hash = hashBytes(&unsignedZero, sizeof(unsignedZero), hash);
            }
        }
        return hash;
    }

    bool bake(const std::vector<Primitive> &primitives, const Settings &settings, std::vector<unsigned char> *bytes, std::string *error, bool *hasNoFloor)
    {
        if (hasNoFloor)
        {
            *hasNoFloor = false;
        }
        const char *noFloor = "there is no floor to walk on";
        if (!isWithin(settings.m_cellSize, 0.01, 100) || !isWithin(settings.m_cellHeight, 0.01, 100))
        {
            return fail(error, "cellSize and cellHeight must be between 0.01 and 100");
        }
        if (!isWithin(settings.m_agentRadius, 0, 1000) || !isWithin(settings.m_agentHeight, 0.01, 1000) || !isWithin(settings.m_maxClimb, 0, 1000) ||
            !isWithin(settings.m_maxSlope, 0, 89))
        {
            return fail(error, "agentRadius, agentHeight and maxClimb must be from 0 to 1000 (agentHeight above 0) and maxSlope from 0 to 89");
        }
        if (primitives.empty())
        {
            if (hasNoFloor)
            {
                *hasNoFloor = true;
            }
            return fail(error, noFloor);
        }

        std::vector<Mesh> meshes;
        double low[3] = {1e30, 1e30, 1e30}, high[3] = {-1e30, -1e30, -1e30};
        for (const Primitive &primitive : primitives)
        {
            for (double value : primitive.m_size)
            {
                if (!isWithin(value, 0, 1e6))
                {
                    return fail(error, "a shape has a size that is not a number up to 1000000");
                }
            }
            for (double value : primitive.m_matrix)
            {
                if (!isWithin(value, -1e6, 1e6))
                {
                    return fail(error, "a shape is placed by a number that is not between -1000000 and 1000000");
                }
            }
            meshes.push_back(meshOf(primitive));
            for (size_t index = 0; index < meshes.back().m_verts.size(); ++index)
            {
                low[index % 3] = std::min(low[index % 3], (double)meshes.back().m_verts[index]);
                high[index % 3] = std::max(high[index % 3], (double)meshes.back().m_verts[index]);
            }
        }

        const double cell = settings.m_cellSize, cellHeight = settings.m_cellHeight;
        const double width = std::ceil((high[0] - low[0]) / cell - c_rounding) + 2;
        const double depth = std::ceil((high[2] - low[2]) / cell - c_rounding) + 2;
        const double heights = std::ceil((high[1] - low[1]) / cellHeight - c_rounding) + 2;
        const double agentCells = std::ceil(settings.m_agentHeight / cellHeight - c_rounding);
        const double climbCells = std::floor(settings.m_maxClimb / cellHeight + c_rounding);
        const double radiusCells = std::ceil(settings.m_agentRadius / cell - c_rounding);
        if (width > c_maxSide || depth > c_maxSide || width * depth > c_maxCells)
        {
            return fail(error, "the level is too large for this cellSize: " + std::to_string((long long)width) + " by " + std::to_string((long long)depth) +
                                   " cells, with at most 4000000. Use a larger cellSize or a smaller level");
        }
        if (heights > c_maxHeightCells || agentCells > c_maxHeightCells || climbCells > c_maxHeightCells)
        {
            return fail(error, "the level is too tall for this cellHeight. Use a larger cellHeight");
        }
        if (radiusCells > c_maxRadiusCells)
        {
            return fail(error, "agentRadius is more than 255 cells. Use a larger cellSize");
        }
        const int walkableHeight = std::max(3, (int)agentCells);
        const int walkableClimb = (int)climbCells;

        const float bmin[3] = {(float)(low[0] - cell), (float)(low[1] - cellHeight), (float)(low[2] - cell)};
        const float bmax[3] = {(float)(bmin[0] + width * cell), (float)(bmin[1] + heights * cellHeight), (float)(bmin[2] + depth * cell)};

        Context context;
        const auto failStep = [&]() {
            return fail(error, "Recast could not build the navigation mesh" + (context.m_error.empty() ? std::string() : ": " + context.m_error) +
                                   ". A larger cellSize makes a simpler one");
        };

        Heightfield field(rcAllocHeightfield());
        if (!field || !rcCreateHeightfield(&context, *field, (int)width, (int)depth, bmin, bmax, (float)cell, (float)cellHeight))
        {
            return failStep();
        }
        for (const Mesh &mesh : meshes)
        {
            if (!rasterizeSolid(&context, mesh, field.get(), settings.m_maxSlope, walkableClimb))
            {
                return failStep();
            }
        }
        rcFilterLowHangingWalkableObstacles(&context, walkableClimb, *field);
        rcFilterLedgeSpans(&context, walkableHeight, walkableClimb, *field);
        rcFilterWalkableLowHeightSpans(&context, walkableHeight, *field);

        Compact compact(rcAllocCompactHeightfield());
        if (!compact || !rcBuildCompactHeightfield(&context, walkableHeight, walkableClimb, *field, *compact))
        {
            return failStep();
        }
        field.reset();
        if (!rcErodeWalkableArea(&context, (int)radiusCells, *compact) || !rcBuildDistanceField(&context, *compact) ||
            !rcBuildRegions(&context, *compact, 0, 8 * 8, 20 * 20))
        {
            return failStep();
        }
        Contours contours(rcAllocContourSet());
        if (!contours || !rcBuildContours(&context, *compact, 1.3f, (int)(12 / cell), *contours))
        {
            return failStep();
        }
        PolyMesh polygons(rcAllocPolyMesh());
        if (!polygons || !rcBuildPolyMesh(&context, *contours, DT_VERTS_PER_POLYGON, *polygons))
        {
            return failStep();
        }
        if (polygons->npolys == 0)
        {
            if (hasNoFloor)
            {
                *hasNoFloor = true;
            }
            return fail(error, noFloor);
        }
        if (polygons->nverts >= 0xffff)
        {
            return fail(error, "the navigation mesh has more than 65534 vertices. Use a larger cellSize or a smaller level");
        }
        Detail detail(rcAllocPolyMeshDetail());
        if (!detail || !rcBuildPolyMeshDetail(&context, *polygons, *compact, (float)(cell * 6), (float)cellHeight, *detail))
        {
            return failStep();
        }
        for (int index = 0; index < polygons->npolys; ++index)
        {
            polygons->flags[index] = 1;
        }

        dtNavMeshCreateParams params;
        std::memset(&params, 0, sizeof(params));
        params.verts = polygons->verts;
        params.vertCount = polygons->nverts;
        params.polys = polygons->polys;
        params.polyFlags = polygons->flags;
        params.polyAreas = polygons->areas;
        params.polyCount = polygons->npolys;
        params.nvp = polygons->nvp;
        params.detailMeshes = detail->meshes;
        params.detailVerts = detail->verts;
        params.detailVertsCount = detail->nverts;
        params.detailTris = detail->tris;
        params.detailTriCount = detail->ntris;
        params.walkableHeight = (float)settings.m_agentHeight;
        params.walkableRadius = (float)settings.m_agentRadius;
        params.walkableClimb = (float)settings.m_maxClimb;
        rcVcopy(params.bmin, polygons->bmin);
        rcVcopy(params.bmax, polygons->bmax);
        params.cs = (float)cell;
        params.ch = (float)cellHeight;
        params.buildBvTree = true;

        unsigned char *tile = nullptr;
        int tileSize = 0;
        if (!dtCreateNavMeshData(&params, &tile, &tileSize))
        {
            return fail(error, "Detour could not build the navigation mesh. A larger cellSize makes a simpler one");
        }

        Header header;
        std::memset(&header, 0, sizeof(header));
        std::memcpy(header.m_magic, c_magic, sizeof(header.m_magic));
        header.m_version = c_version;
        header.m_dataSize = (uint32_t)tileSize;
        header.m_checksum = (uint32_t)hashBytes(tile, (size_t)tileSize);
        header.m_sourceHash = sourceHash(primitives, settings);
        header.m_agentRadius = (float)settings.m_agentRadius;
        header.m_agentHeight = (float)settings.m_agentHeight;
        header.m_maxClimb = (float)settings.m_maxClimb;
        bytes->assign(reinterpret_cast<const unsigned char *>(&header), reinterpret_cast<const unsigned char *>(&header) + sizeof(header));
        bytes->insert(bytes->end(), tile, tile + tileSize);
        dtFree(tile);
        return true;
    }
}

// fried_import has no Haxe to call these, and no last error to set.
#ifndef FRIED_NAV_NO_C_API
namespace
{
    std::vector<unsigned char> s_baked;
}

extern "C"
{
    int fried_nav_bake(const double *primitives, int count, const double *settings)
    {
        if (count < 0 || (count > 0 && !primitives) || !settings)
        {
            fried_set_last_error("navigation3d: nothing to bake");
            return -1;
        }
        std::vector<fried_navmesh::Primitive> shapes((size_t)count);
        for (int index = 0; index < count; ++index)
        {
            const double *values = primitives + (size_t)index * 16;
            shapes[(size_t)index].m_shape = values[0] >= 1 && values[0] <= 3 ? (int)values[0] : 0;
            std::copy(values + 1, values + 4, shapes[(size_t)index].m_size);
            std::copy(values + 4, values + 16, shapes[(size_t)index].m_matrix);
        }
        fried_navmesh::Settings chosen;
        chosen.m_agentRadius = settings[0];
        chosen.m_agentHeight = settings[1];
        chosen.m_maxClimb = settings[2];
        chosen.m_maxSlope = settings[3];
        chosen.m_cellSize = settings[4];
        chosen.m_cellHeight = settings[5];
        std::string error;
        if (!fried_navmesh::bake(shapes, chosen, &s_baked, &error))
        {
            s_baked.clear();
            fried_set_last_error(("navigation3d: " + error).c_str());
            return -1;
        }
        return (int)s_baked.size();
    }

    void fried_nav_bake_take(unsigned char *destination)
    {
        if (destination && !s_baked.empty())
        {
            std::memcpy(destination, s_baked.data(), s_baked.size());
        }
        std::vector<unsigned char>().swap(s_baked);
    }
}
#endif
