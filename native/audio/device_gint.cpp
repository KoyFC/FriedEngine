#include "audio/device.h"

#include "last_error.h"

// There is no audio output to open: the silent device is the only one, and the engine opens it when the real one fails.

int fried_audio_open_device()
{
    fried_set_last_error("The fx-CG50 has no audio output");
    return -1;
}

int fried_audio_open_silent()
{
    return 0;
}

void fried_audio_close()
{
}
