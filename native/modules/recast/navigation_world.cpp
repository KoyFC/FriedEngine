#include "modules/recast/navigation_world.h"

#include "modules/recast/navmesh_format.h"
#include "handle_pool.h"
#include "last_error.h"

#include <DetourAlloc.h>
#include <DetourCommon.h>
#include <DetourNavMesh.h>
#include <DetourNavMeshQuery.h>

#include <algorithm>
#include <cmath>
#include <cstring>
#include <vector>

namespace
{
    constexpr int c_maxNodes = 2048;
    constexpr int c_maxPolys = 512;
    constexpr int c_maxPoints = 1024;

    struct Navigation
    {
        dtNavMesh *m_mesh = nullptr;
        dtNavMeshQuery *m_query = nullptr;
        dtQueryFilter m_filter;
        float m_extents[3] = {};

        ~Navigation()
        {
            dtFreeNavMeshQuery(m_query);
            dtFreeNavMesh(m_mesh);
        }
    };

    HandlePool<Navigation> s_meshes;

    // Detour trusts the counts and indices of a tile, so all of them are checked before it sees one.
    bool isSoundTile(const unsigned char *data, size_t size)
    {
        if (size < sizeof(dtMeshHeader))
        {
            return false;
        }
        const dtMeshHeader *header = reinterpret_cast<const dtMeshHeader *>(data);
        const int counts[] = {header->polyCount, header->vertCount, header->maxLinkCount, header->detailMeshCount, header->detailVertCount,
                              header->detailTriCount, header->bvNodeCount};
        for (int count : counts)
        {
            if (count < 0 || count > (1 << 20))
            {
                return false;
            }
        }
        if (header->magic != DT_NAVMESH_MAGIC || header->version != DT_NAVMESH_VERSION || header->polyCount < 1 || header->vertCount < 3 ||
            header->vertCount > 0xffff || header->maxLinkCount < 1 || header->detailMeshCount != header->polyCount || header->offMeshConCount != 0 ||
            header->offMeshBase != header->polyCount || header->x != 0 || header->y != 0 || header->layer != 0 || !std::isfinite(header->bvQuantFactor))
        {
            return false;
        }
        for (int axis = 0; axis < 3; ++axis)
        {
            if (!std::isfinite(header->bmin[axis]) || !std::isfinite(header->bmax[axis]))
            {
                return false;
            }
        }

        const size_t headerSize = dtAlign4(sizeof(dtMeshHeader));
        const size_t vertsSize = dtAlign4(sizeof(float) * 3 * header->vertCount);
        const size_t polysSize = dtAlign4(sizeof(dtPoly) * header->polyCount);
        const size_t linksSize = dtAlign4(sizeof(dtLink) * header->maxLinkCount);
        const size_t meshesSize = dtAlign4(sizeof(dtPolyDetail) * header->detailMeshCount);
        const size_t detailVertsSize = dtAlign4(sizeof(float) * 3 * header->detailVertCount);
        const size_t detailTrisSize = dtAlign4(sizeof(unsigned char) * 4 * header->detailTriCount);
        const size_t treeSize = dtAlign4(sizeof(dtBVNode) * header->bvNodeCount);
        if (size != headerSize + vertsSize + polysSize + linksSize + meshesSize + detailVertsSize + detailTrisSize + treeSize)
        {
            return false;
        }

        // A vertex that is not a number, or too far to measure, leaves Detour with no closest point.
        const auto areSound = [](const unsigned char *bytes, int count) {
            const float *values = reinterpret_cast<const float *>(bytes);
            return std::all_of(values, values + count * 3, [](float value) { return std::fabs(value) <= 1e7f; });
        };
        if (!areSound(data + headerSize, header->vertCount) ||
            !areSound(data + headerSize + vertsSize + polysSize + linksSize + meshesSize, header->detailVertCount))
        {
            return false;
        }

        const dtPoly *polys = reinterpret_cast<const dtPoly *>(data + headerSize + vertsSize);
        const dtPolyDetail *meshes = reinterpret_cast<const dtPolyDetail *>(data + headerSize + vertsSize + polysSize + linksSize);
        const unsigned char *tris = data + headerSize + vertsSize + polysSize + linksSize + meshesSize + detailVertsSize;
        const dtBVNode *tree = reinterpret_cast<const dtBVNode *>(tris + detailTrisSize);
        for (int index = 0; index < header->polyCount; ++index)
        {
            const dtPoly &poly = polys[index];
            if (poly.vertCount < 3 || poly.vertCount > DT_VERTS_PER_POLYGON || poly.getType() != DT_POLYTYPE_GROUND)
            {
                return false;
            }
            for (int corner = 0; corner < poly.vertCount; ++corner)
            {
                const unsigned short neighbour = poly.neis[corner];
                if (poly.verts[corner] >= header->vertCount || (!(neighbour & DT_EXT_LINK) && neighbour > header->polyCount))
                {
                    return false;
                }
            }
            const dtPolyDetail &detail = meshes[index];
            if ((size_t)detail.vertBase + detail.vertCount > (size_t)header->detailVertCount ||
                (size_t)detail.triBase + detail.triCount > (size_t)header->detailTriCount)
            {
                return false;
            }
            bool hasBoundary = false;
            for (int triangle = 0; triangle < detail.triCount; ++triangle)
            {
                const unsigned char *corners = tris + (detail.triBase + triangle) * 4;
                hasBoundary = hasBoundary || (corners[3] & 0x15) != 0;
                for (int corner = 0; corner < 3; ++corner)
                {
                    if (corners[corner] >= poly.vertCount + detail.vertCount)
                    {
                        return false;
                    }
                }
            }
            if (!hasBoundary)
            {
                return false;
            }
        }
        for (int index = 0; index < header->bvNodeCount; ++index)
        {
            const int node = tree[index].i;
            if (node >= header->polyCount || (node < 0 && (long long)index - node > header->bvNodeCount))
            {
                return false;
            }
        }
        return true;
    }

    Navigation *find(int nav)
    {
        Navigation *found = s_meshes.get(nav);
        if (!found)
        {
            fried_set_last_error("navigation3d: no such navigation mesh");
        }
        return found;
    }

    bool readPoint(const double *point, float *out)
    {
        for (int axis = 0; axis < 3; ++axis)
        {
            out[axis] = point ? (float)point[axis] : NAN;
            if (!std::isfinite(out[axis]))
            {
                fried_set_last_error("navigation3d: a point is not a number");
                return false;
            }
        }
        return true;
    }

    void writePoint(const float *point, double *out)
    {
        for (int axis = 0; axis < 3; ++axis)
        {
            out[axis] = point[axis];
        }
    }

    dtPolyRef nearest(Navigation *navigation, const float *point, float *out)
    {
        dtPolyRef polygon = 0;
        if (dtStatusFailed(navigation->m_query->findNearestPoly(point, navigation->m_extents, &navigation->m_filter, &polygon, out)))
        {
            return 0;
        }
        // Detour clamps the search to the tile, and so finds polygons from any distance beside it.
        for (int axis = 0; axis < 3; ++axis)
        {
            if (polygon && std::fabs(out[axis] - point[axis]) > navigation->m_extents[axis])
            {
                return 0;
            }
        }
        return polygon;
    }
}

extern "C"
{
    int fried_nav_load(const unsigned char *data, int size)
    {
        fried_navmesh::Header header;
        if (!data || size < (int)sizeof(header))
        {
            fried_set_last_error("navigation3d: the navigation mesh is cut short");
            return -1;
        }
        std::memcpy(&header, data, sizeof(header));
        if (std::memcmp(header.m_magic, fried_navmesh::c_magic, sizeof(header.m_magic)) != 0)
        {
            fried_set_last_error("navigation3d: not a navigation mesh");
            return -1;
        }
        if (header.m_version != fried_navmesh::c_version)
        {
            fried_set_last_error("navigation3d: the navigation mesh has another format version, import the assets again");
            return -1;
        }
        const size_t dataSize = (size_t)size - sizeof(header);
        if (header.m_dataSize != dataSize || header.m_checksum != (uint32_t)fried_navmesh::hashBytes(data + sizeof(header), dataSize) ||
            !std::isfinite(header.m_agentRadius) || !std::isfinite(header.m_agentHeight))
        {
            fried_set_last_error("navigation3d: the navigation mesh is damaged");
            return -1;
        }

        // Detour writes into the tile, and frees it with the mesh once it has it.
        unsigned char *tile = static_cast<unsigned char *>(dtAlloc((int)dataSize, DT_ALLOC_PERM));
        if (!tile)
        {
            fried_set_last_error("navigation3d: out of memory");
            return -1;
        }
        std::memcpy(tile, data + sizeof(header), dataSize);
        Navigation *navigation = new Navigation();
        navigation->m_mesh = dtAllocNavMesh();
        navigation->m_query = dtAllocNavMeshQuery();
        if (!isSoundTile(tile, dataSize) || !navigation->m_mesh || dtStatusFailed(navigation->m_mesh->init(tile, (int)dataSize, DT_TILE_FREE_DATA)))
        {
            dtFree(tile);
            delete navigation;
            fried_set_last_error("navigation3d: the navigation mesh is damaged");
            return -1;
        }
        if (!navigation->m_query || dtStatusFailed(navigation->m_query->init(navigation->m_mesh, c_maxNodes)))
        {
            delete navigation;
            fried_set_last_error("navigation3d: out of memory");
            return -1;
        }
        const float reach = std::max(header.m_agentRadius * 4.0f, 2.0f);
        navigation->m_extents[0] = reach;
        navigation->m_extents[1] = std::max(header.m_agentHeight, 1.0f);
        navigation->m_extents[2] = reach;
        return s_meshes.store(navigation);
    }

    void fried_nav_destroy(int nav)
    {
        delete s_meshes.release(nav);
    }

    int fried_nav_find_path(int nav, const double *from, const double *to, double *points, int maxPoints, int *isPartial)
    {
        if (isPartial)
        {
            *isPartial = 0;
        }
        Navigation *navigation = find(nav);
        float start[3], end[3];
        if (!navigation || !readPoint(from, start) || !readPoint(to, end))
        {
            return -1;
        }
        if (!points || maxPoints < 1)
        {
            fried_set_last_error("navigation3d: a path needs somewhere to go");
            return -1;
        }
        maxPoints = std::min(maxPoints, c_maxPoints);

        float startOnMesh[3], endOnMesh[3];
        const dtPolyRef startPolygon = nearest(navigation, start, startOnMesh);
        const dtPolyRef endPolygon = nearest(navigation, end, endOnMesh);
        if (!startPolygon || !endPolygon)
        {
            return 0;
        }
        dtPolyRef polygons[c_maxPolys];
        int polygonCount = 0;
        const dtStatus status = navigation->m_query->findPath(startPolygon, endPolygon, startOnMesh, endOnMesh, &navigation->m_filter, polygons,
                                                              &polygonCount, c_maxPolys);
        if (dtStatusFailed(status) || polygonCount == 0)
        {
            fried_set_last_error("navigation3d: the path could not be searched");
            return -1;
        }
        bool isShort = dtStatusDetail(status, DT_PARTIAL_RESULT | DT_OUT_OF_NODES | DT_BUFFER_TOO_SMALL) || polygons[polygonCount - 1] != endPolygon;
        if (polygons[polygonCount - 1] != endPolygon)
        {
            float closest[3];
            navigation->m_query->closestPointOnPoly(polygons[polygonCount - 1], endOnMesh, closest, nullptr);
            dtVcopy(endOnMesh, closest);
        }

        std::vector<float> straight((size_t)maxPoints * 3);
        int count = 0;
        const dtStatus straightStatus = navigation->m_query->findStraightPath(startOnMesh, endOnMesh, polygons, polygonCount, straight.data(),
                                                                              nullptr, nullptr, &count, maxPoints);
        if (dtStatusFailed(straightStatus))
        {
            fried_set_last_error("navigation3d: the path could not be straightened");
            return -1;
        }
        isShort = isShort || dtStatusDetail(straightStatus, DT_BUFFER_TOO_SMALL);
        for (int index = 0; index < count; ++index)
        {
            writePoint(&straight[(size_t)index * 3], points + index * 3);
        }
        if (isPartial)
        {
            *isPartial = isShort ? 1 : 0;
        }
        return count;
    }

    int fried_nav_nearest(int nav, const double *point, double *out)
    {
        Navigation *navigation = find(nav);
        float wanted[3], found[3];
        if (!navigation || !out || !readPoint(point, wanted))
        {
            return -1;
        }
        if (!nearest(navigation, wanted, found))
        {
            return 0;
        }
        writePoint(found, out);
        return 1;
    }

    int fried_nav_raycast(int nav, const double *from, const double *to, double *out)
    {
        Navigation *navigation = find(nav);
        float start[3], end[3], startOnMesh[3];
        if (!navigation || !out || !readPoint(from, start) || !readPoint(to, end))
        {
            return -1;
        }
        const dtPolyRef polygon = nearest(navigation, start, startOnMesh);
        if (!polygon)
        {
            fried_set_last_error("navigation3d: the ray starts off the navigation mesh");
            return -1;
        }
        float along = 0.0f;
        float normal[3];
        dtPolyRef polygons[c_maxPolys];
        int polygonCount = 0;
        if (dtStatusFailed(navigation->m_query->raycast(polygon, startOnMesh, end, &navigation->m_filter, &along, normal, polygons, &polygonCount,
                                                        c_maxPolys)))
        {
            fried_set_last_error("navigation3d: the ray could not be cast");
            return -1;
        }
        const bool isBlocked = along <= 1.0f;
        float hit[3];
        dtVlerp(hit, startOnMesh, end, isBlocked ? along : 1.0f);
        writePoint(hit, out);
        out[3] = isBlocked ? along : 1.0;
        return isBlocked ? 1 : 0;
    }
}
