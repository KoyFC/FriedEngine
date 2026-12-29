#include "platform/application.h"
#include "platform/gamepad.h"
#include "last_error.h"

#include <SDL.h>
#include <SDL_image.h>
#include <SDL_ttf.h>

#ifdef __3DS__
#include <3ds.h>
#elif defined(__EMSCRIPTEN__)
#include <emscripten.h>
#endif

int fried_application_init()
{
#ifdef __3DS__
    // SDL2main would ask for the New 3DS's clock and cache, but hxcpp brings its own main().
    osSetSpeedupEnable(true);
#endif

    SDL_SetHint(SDL_HINT_TOUCH_MOUSE_EVENTS, "0");

#if defined(__ANDROID__) && defined(FRIED_ANDROID_ORIENTATIONS)
    // SDL turns the activity to these when the window is made, and lets it turn between them.
    SDL_SetHint(SDL_HINT_ORIENTATIONS, FRIED_ANDROID_ORIENTATIONS);
#endif

    if (SDL_Init(SDL_INIT_VIDEO | SDL_INIT_GAMECONTROLLER) != 0)
    {
        fried_capture_sdl_error();
        return -1;
    }

    // Every cleanup call below would overwrite the error, so it is captured first.
    if ((IMG_Init(IMG_INIT_PNG) & IMG_INIT_PNG) == 0)
    {
        fried_capture_sdl_error();
        SDL_Quit();
        return -1;
    }

    if (TTF_Init() != 0)
    {
        fried_capture_sdl_error();
        IMG_Quit();
        SDL_Quit();
        return -1;
    }

    fried_gamepad_init();

    return 0;
}

void fried_application_shutdown()
{
    fried_gamepad_shutdown();
    TTF_Quit();
    IMG_Quit();
    SDL_Quit();
}

#ifdef __EMSCRIPTEN__
// The browser draws only between the callbacks it runs, so the loop has to hand
// control back for every frame. Asyncify suspends the Haxe stack until then.
EM_ASYNC_JS(void, fried_web_next_frame, (), {
    await new Promise(resolve => requestAnimationFrame(resolve));
});

int fried_application_wait_for_host_frame()
{
    fried_web_next_frame();
    return 1;
}
#else
int fried_application_wait_for_host_frame()
{
    return 0;
}
#endif
