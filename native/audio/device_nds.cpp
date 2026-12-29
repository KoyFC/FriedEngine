#include "audio/device.h"

#include "audio/audio_nds.h"

#include <nds.h>

namespace
{
    void updateAudio()
    {
        fried_sound_update();
        fried_music_update();
    }

    void startMixing()
    {
        fried_sound_init();
        fried_events_set_audio_update(updateAudio);
    }
}

// The ARM7 drives the sound hardware, and the ARM9 asks it to through calico.
int fried_audio_open_device()
{
    soundInit();
    soundPowerOn();
    startMixing();
    return 0;
}

int fried_audio_open_silent()
{
    startMixing();
    return 0;
}

void fried_audio_close()
{
    fried_events_set_audio_update(nullptr);
}
