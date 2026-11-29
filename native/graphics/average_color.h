#pragma once

#include <cstdint>

// The color an image has on average, each pixel counting by how opaque it is, which the renderers that cannot paint an image over a triangle fill it with.
class FriedAverageColor
{
public:
    void add(int red, int green, int blue, int alpha)
    {
        m_red += (uint64_t)red * alpha;
        m_green += (uint64_t)green * alpha;
        m_blue += (uint64_t)blue * alpha;
        m_alpha += (uint64_t)alpha;
        ++m_count;
    }

    // Opaque white for an image with nothing in it, and an alpha of the pixels' mean.
    uint32_t argb() const
    {
        if (m_alpha == 0)
        {
            return 0xffffffffu;
        }
        uint32_t red = (uint32_t)((m_red + m_alpha / 2) / m_alpha);
        uint32_t green = (uint32_t)((m_green + m_alpha / 2) / m_alpha);
        uint32_t blue = (uint32_t)((m_blue + m_alpha / 2) / m_alpha);
        uint32_t alpha = (uint32_t)((m_alpha + m_count / 2) / m_count);
        return alpha << 24 | red << 16 | green << 8 | blue;
    }

private:
    uint64_t m_red = 0;
    uint64_t m_green = 0;
    uint64_t m_blue = 0;
    uint64_t m_alpha = 0;
    uint64_t m_count = 0;
};
