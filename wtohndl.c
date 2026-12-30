#include <stdio.h>

#include <mvs/wto.h>

#include "wtoq.h"

/* Called for every intercepted WTO */
void handle_wto(const struct wto_slot *msg, unsigned short my_asid) {
    /* Suppress messages emitted by our own Started Task to avoid loops */
    if (msg->asid == my_asid) {
        return;
    }

    /* Replace with your custom WTO processing logic */
}
