#pragma once

#include <cstddef>
#include <cstdint>

// A .navmesh file: this header, then the data of one Detour tile with 32 bit polygon references. Little endian, as every platform that reads it is.
namespace fried_navmesh
{
    struct Header
    {
        char m_magic[4];
        uint32_t m_version;
        uint32_t m_dataSize;
        uint32_t m_checksum;
        // Of what was baked and the settings, so it is not baked again while they stay the same.
        uint64_t m_sourceHash;
        float m_agentRadius;
        float m_agentHeight;
        float m_maxClimb;
        uint32_t m_reserved;
    };
    static_assert(sizeof(Header) == 40, "the header is read by other machines");

    constexpr char c_magic[4] = {'F', 'N', 'A', 'V'};
    constexpr uint32_t c_version = 1;
    constexpr uint64_t c_hashSeed = 14695981039346656037ull;

    // FNV-1a.
    inline uint64_t hashBytes(const void *bytes, size_t size, uint64_t hash = c_hashSeed)
    {
        const unsigned char *data = static_cast<const unsigned char *>(bytes);
        for (size_t index = 0; index < size; ++index)
        {
            hash = (hash ^ data[index]) * 1099511628211ull;
        }
        return hash;
    }
}
