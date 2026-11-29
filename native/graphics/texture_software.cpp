#include "graphics/texture.h"
#include "graphics/average_color.h"

#include "handle_pool.h"
#include "last_error.h"
#include "graphics/import_chunk.h"
#include "graphics/renderer.h"
#include "graphics/software_frame.h"

#include <fcntl.h>
#include <unistd.h>

#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <new>

// With no SDL2_image underneath, PNGs are decoded with stb_image, the same
// decoder SDL2_image uses on the other platforms, and only its PNG one.
#define STB_IMAGE_IMPLEMENTATION
#define STBI_ONLY_PNG
#define STBI_NO_STDIO
#define STBI_NO_LINEAR
#define STBI_NO_HDR
#include "third_party/stb_image.h"

namespace
{
    HandlePool<FriedSoftwareTexture> s_textures;
    int s_generation = 0;

    void destroy(FriedSoftwareTexture *texture)
    {
        if (!texture)
        {
            return;
        }
        delete[] texture->m_pixels;
        delete[] texture->m_alpha;
        delete texture;
    }

    // One read for the whole file: on the calculator each call into the
    // filesystem is a world switch to the OS and back.
    unsigned char *readFile(const char *path, int &size)
    {
        int fd = open(path, O_RDONLY);
        if (fd < 0)
        {
            fried_set_last_error("No such file");
            return nullptr;
        }

        off_t end = lseek(fd, 0, SEEK_END);
        unsigned char *contents = end > 0 ? new (std::nothrow) unsigned char[end] : nullptr;
        bool read = contents && lseek(fd, 0, SEEK_SET) == 0 && ::read(fd, contents, end) == end;
        close(fd);

        if (!read)
        {
            delete[] contents;
            fried_set_last_error(end > 0 && !contents ? "Not enough memory to read the file" : "Failed to read the file");
            return nullptr;
        }
        size = (int)end;
        return contents;
    }

    FriedSoftwareTexture *convert(const unsigned char *rgba, int width, int height)
    {
        int count = width * height;
        bool translucent = false;
        for (int index = 0; index < count && !translucent; ++index)
        {
            translucent = rgba[index * 4 + 3] != 255;
        }

        FriedSoftwareTexture *texture = new (std::nothrow) FriedSoftwareTexture{width, height, nullptr, nullptr};
        if (texture)
        {
            texture->m_pixels = new (std::nothrow) uint16_t[count];
            texture->m_alpha = translucent ? new (std::nothrow) uint8_t[count] : nullptr;
        }
        if (!texture || !texture->m_pixels || (translucent && !texture->m_alpha))
        {
            destroy(texture);
            return nullptr;
        }

        FriedAverageColor average;
        for (int index = 0; index < count; ++index)
        {
            const unsigned char *pixel = rgba + index * 4;
            average.add(pixel[0], pixel[1], pixel[2], pixel[3]);
            texture->m_pixels[index] = fried_software_pack(pixel[0], pixel[1], pixel[2]);
            if (translucent)
            {
                texture->m_alpha[index] = pixel[3];
            }
        }
        texture->m_average = average.argb();
        return texture;
    }
}

const FriedSoftwareTexture *fried_texture_get_software(int textureId)
{
    return s_textures.get(textureId);
}

int fried_texture_get_software_generation()
{
    return s_generation;
}

int fried_texture_create_blank(int rendererId, int width, int height)
{
    if (fried_renderer_get_width(rendererId) <= 0)
    {
        fried_set_last_error("No such renderer");
        return -1;
    }

    FriedSoftwareTexture *texture = new (std::nothrow) FriedSoftwareTexture{width, height, nullptr, nullptr};
    if (texture)
    {
        texture->m_alpha = new (std::nothrow) uint8_t[width * height]();
    }
    if (!texture || !texture->m_alpha)
    {
        destroy(texture);
        fried_set_last_error("Not enough memory for a blank texture");
        return -1;
    }
    ++s_generation;
    return s_textures.store(texture);
}

bool fried_texture_write_alpha(int textureId, int x, int y, const uint8_t *alpha, int width, int height)
{
    FriedSoftwareTexture *texture = s_textures.get(textureId);
    if (!texture || !texture->m_alpha || x < 0 || y < 0 || x + width > texture->m_width || y + height > texture->m_height)
    {
        return false;
    }
    for (int row = 0; row < height; ++row)
    {
        std::memcpy(texture->m_alpha + (y + row) * texture->m_width + x, alpha + row * width, width);
    }
    ++s_generation;
    return true;
}

int fried_texture_load(int rendererId, const char *path)
{
    if (fried_renderer_get_width(rendererId) <= 0 || !path)
    {
        fried_set_last_error("No such renderer, or no path given");
        return -1;
    }

    int size = 0;
    unsigned char *contents = readFile(path, size);
    if (!contents)
    {
        return -1;
    }

    int width = 0, height = 0, channels = 0;
    FriedImportInfo info = fried_read_import_chunk(contents, (size_t)size);
    unsigned char *rgba = stbi_load_from_memory(contents, size, &width, &height, &channels, 4);
    delete[] contents;
    if (!rgba)
    {
        fried_set_last_error(stbi_failure_reason());
        return -1;
    }

    // The software renderer draws a texture as big as the image it stands for, so one an importer made smaller is stretched back to that size.
    int imported = fried_import_downscale(info, width);
    unsigned char *stretched = nullptr;
    if (imported > 1)
    {
        stretched = new (std::nothrow) unsigned char[(size_t)info.m_width * info.m_height * 4];
        if (stretched)
        {
            for (int y = 0; y < info.m_height; ++y)
            {
                for (int x = 0; x < info.m_width; ++x)
                {
                    int sourceX = std::min(x / imported, width - 1);
                    int sourceY = std::min(y / imported, height - 1);
                    std::memcpy(stretched + ((size_t)y * info.m_width + x) * 4, rgba + ((size_t)sourceY * width + sourceX) * 4, 4);
                }
            }
            width = info.m_width;
            height = info.m_height;
        }
    }

    FriedSoftwareTexture *texture = convert(stretched ? stretched : rgba, width, height);
    delete[] stretched;
    stbi_image_free(rgba);
    if (!texture)
    {
        char message[96];
        std::snprintf(message, sizeof(message), "Not enough memory for a %dx%d image", width, height);
        fried_set_last_error(message);
        return -1;
    }

    ++s_generation;
    return s_textures.store(texture);
}

void fried_texture_destroy(int textureId)
{
    destroy(s_textures.release(textureId));
    ++s_generation;
}

int fried_texture_get_width(int textureId)
{
    const FriedSoftwareTexture *texture = s_textures.get(textureId);
    return texture ? texture->m_width : 0;
}

int fried_texture_get_height(int textureId)
{
    const FriedSoftwareTexture *texture = s_textures.get(textureId);
    return texture ? texture->m_height : 0;
}

int fried_texture_get_downscale(int textureId)
{
    return s_textures.get(textureId) ? 1 : 0;
}

unsigned int fried_texture_get_average_argb(int textureId)
{
    const FriedSoftwareTexture *texture = s_textures.get(textureId);
    return texture ? texture->m_average : 0xffffffffu;
}
