#include "audio/device.h"
#include "last_error.h"

#include <SDL.h>
#include <SDL_mixer.h>

namespace
{
#if defined(__vita__) || defined(__SWITCH__)
    // Both consoles mix at 48 kHz natively, so anything else resamples.
    constexpr int s_audioFrequency = 48000;
    constexpr int s_audioChunkSize = 1024;
#else
    constexpr int s_audioFrequency = 44100;
    constexpr int s_audioChunkSize = 2048;
#endif
    constexpr int s_audioChannels = 2;
}

int fried_audio_open_device()
{
    if (SDL_InitSubSystem(SDL_INIT_AUDIO) != 0)
    {
        fried_capture_sdl_error();
        return -1;
    }

    if (Mix_OpenAudio(s_audioFrequency, MIX_DEFAULT_FORMAT, s_audioChannels, s_audioChunkSize) != 0)
    {
        fried_capture_sdl_error();
        SDL_QuitSubSystem(SDL_INIT_AUDIO);
        return -1;
    }

    return 0;
}

int fried_audio_open_silent()
{
    SDL_SetHintWithPriority(SDL_HINT_AUDIODRIVER, "dummy", SDL_HINT_OVERRIDE);
    return fried_audio_open_device();
}

void fried_audio_close()
{
    Mix_CloseAudio();
    Mix_Quit();
}
