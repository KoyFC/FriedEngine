#include "platform/application.h"

// gint brings the calculator up before main() and takes it down after, so
// there is nothing left to initialize here.

int fried_application_init()
{
    return 0;
}

void fried_application_shutdown()
{
}

int fried_application_wait_for_host_frame()
{
    return 0;
}
