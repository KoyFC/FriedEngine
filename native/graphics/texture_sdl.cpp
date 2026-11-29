#include "graphics/texture.h"
#include "graphics/mesh_sdl.h"

#include "handle_pool.h"
#include "last_error.h"
#include "graphics/display.h"
#include "graphics/renderer.h"
#include "graphics/import_chunk.h"

#include <SDL.h>
#include <SDL_image.h>

#include <unordered_map>
#include <vector>

namespace
{
    HandlePool<SDL_Texture> s_textures;

    // The textures that are stored smaller than the image they stand for, by how many times.
    std::unordered_map<int, int> s_downscales;

    int storeFiltered(SDL_Texture *texture, int filter = 0, int downscale = 1)
    {
        bool isLinear = filter == 0 ? fried_display_filters_linearly() : filter == 2;
        SDL_SetTextureScaleMode(texture, isLinear ? SDL_ScaleModeLinear : SDL_ScaleModeNearest);
        int id = s_textures.store(texture);
        if (id >= 0 && downscale > 1)
        {
            s_downscales[id] = downscale;
        }
        return id;
    }
}

int fried_texture_sdl_downscale(int textureId)
{
    auto found = s_downscales.find(textureId);
    return found == s_downscales.end() ? 1 : found->second;
}

SDL_Texture *fried_texture_get_sdl(int textureId)
{
    return s_textures.get(textureId);
}

int fried_texture_load(int rendererId, const char *path)
{
    fried_mesh_sdl_leave();
    SDL_Renderer *renderer = fried_renderer_get_sdl(rendererId);
    if (!renderer || !path)
    {
        fried_set_last_error("No such renderer, or no path given");
        return -1;
    }

    // A file the importer wrote says what size it stands for and how it is filtered.
    size_t size = 0;
    void *contents = SDL_LoadFile(path, &size);
    if (!contents)
    {
        fried_capture_sdl_error();
        return -1;
    }
    FriedImportInfo info = fried_read_import_chunk((const unsigned char *)contents, size);
    SDL_Texture *texture = IMG_LoadTexture_RW(renderer, SDL_RWFromConstMem(contents, (int)size), 1);
    SDL_free(contents);
    if (!texture)
    {
        fried_capture_sdl_error();
        return -1;
    }

    int width = 0;
    SDL_QueryTexture(texture, nullptr, nullptr, &width, nullptr);
    return storeFiltered(texture, info.m_filter, fried_import_downscale(info, width));
}

int fried_texture_load_memory(int rendererId, const unsigned char *data, int size)
{
    fried_mesh_sdl_leave();
    SDL_Renderer *renderer = fried_renderer_get_sdl(rendererId);
    if (!renderer || !data || size <= 0)
    {
        fried_set_last_error("No such renderer, or no image given");
        return -1;
    }

    FriedImportInfo info = fried_read_import_chunk(data, (size_t)size);
    SDL_Texture *texture = IMG_LoadTexture_RW(renderer, SDL_RWFromConstMem(data, size), 1);
    if (!texture)
    {
        fried_capture_sdl_error();
        return -1;
    }

    int width = 0;
    SDL_QueryTexture(texture, nullptr, nullptr, &width, nullptr);
    return storeFiltered(texture, info.m_filter, fried_import_downscale(info, width));
}

int fried_texture_create_blank(int rendererId, int width, int height)
{
    fried_mesh_sdl_leave();
    SDL_Renderer *renderer = fried_renderer_get_sdl(rendererId);
    if (!renderer)
    {
        fried_set_last_error("No such renderer");
        return -1;
    }

    SDL_Texture *texture = SDL_CreateTexture(renderer, SDL_PIXELFORMAT_ARGB8888, SDL_TEXTUREACCESS_STATIC, width, height);
    if (!texture)
    {
        fried_capture_sdl_error();
        return -1;
    }

    // SDL leaves a new texture's contents undefined.
    std::vector<Uint32> transparent((size_t)width * height, 0);
    if (SDL_UpdateTexture(texture, nullptr, transparent.data(), width * (int)sizeof(Uint32)) != 0)
    {
        fried_capture_sdl_error();
        SDL_DestroyTexture(texture);
        return -1;
    }
    SDL_SetTextureBlendMode(texture, SDL_BLENDMODE_BLEND);
    return storeFiltered(texture);
}

bool fried_texture_write(int textureId, int x, int y, SDL_Surface *surface, const SDL_Rect *sourceRect)
{
    fried_mesh_sdl_leave();
    SDL_Texture *texture = fried_texture_get_sdl(textureId);
    if (!texture || !surface || !sourceRect)
    {
        fried_set_last_error("No such texture, or no surface given");
        return false;
    }

    Uint32 format = 0;
    SDL_QueryTexture(texture, &format, nullptr, nullptr, nullptr);
    SDL_Surface *converted = SDL_ConvertSurfaceFormat(surface, format, 0);
    if (!converted)
    {
        fried_capture_sdl_error();
        return false;
    }

    const Uint8 *firstPixel = (const Uint8 *)converted->pixels + sourceRect->y * converted->pitch + sourceRect->x * converted->format->BytesPerPixel;
    SDL_Rect destination = {x, y, sourceRect->w, sourceRect->h};
    bool isWritten = SDL_UpdateTexture(texture, &destination, firstPixel, converted->pitch) == 0;
    if (!isWritten)
    {
        fried_capture_sdl_error();
    }
    SDL_FreeSurface(converted);
    return isWritten;
}

void fried_texture_destroy(int textureId)
{
    fried_mesh_sdl_leave();
    SDL_Texture *texture = s_textures.release(textureId);
    if (!texture)
    {
        return;
    }
    s_downscales.erase(textureId);
    SDL_DestroyTexture(texture);
}

int fried_texture_get_width(int textureId)
{
    SDL_Texture *texture = fried_texture_get_sdl(textureId);
    if (!texture)
    {
        return 0;
    }
    int width = 0;
    SDL_QueryTexture(texture, nullptr, nullptr, &width, nullptr);
    return width * fried_texture_sdl_downscale(textureId);
}

int fried_texture_get_height(int textureId)
{
    SDL_Texture *texture = fried_texture_get_sdl(textureId);
    if (!texture)
    {
        return 0;
    }
    int height = 0;
    SDL_QueryTexture(texture, nullptr, nullptr, nullptr, &height);
    return height * fried_texture_sdl_downscale(textureId);
}

int fried_texture_get_downscale(int textureId)
{
    return fried_texture_get_sdl(textureId) ? 1 : 0;
}

unsigned int fried_texture_get_average_argb(int)
{
    return 0xffffffffu;
}
