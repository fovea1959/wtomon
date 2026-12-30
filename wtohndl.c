#include <stdio.h>
#include <string.h>
#include "wtoq.h"
#include "wtohndl.h"

static unsigned int wto_processed = 0;
static unsigned int wto_self_suppressed = 0;

/* Called for every intercepted WTO */
void handle_wto(const struct wto_slot *msg, unsigned short my_asid) {
    /* Suppress messages emitted by our own Started Task to avoid loops */
    if (msg->asid == my_asid) {
        wto_self_suppressed++;
        return;
    }

    wto_processed++;
    /* Replace with your custom WTO processing logic */
}

/* Format and emit queue/handler statistics via WTO */
static void cmd_stats(const struct wto_queue *q) {
    char reply[120];
    unsigned int pending;

    pending = (q->write_idx - q->read_idx) & (WTOQ_SLOTS - 1);

    sprintf(reply,
            "WTOMON03I STATS: PROC=%u SELF=%u DROP=%u PEND=%u/%u",
            wto_processed,
            wto_self_suppressed,
            q->dropped,
            pending,
            (unsigned int)WTOQ_SLOTS);
    WTOQMSG(reply);
}

/* Called when operator issues: F WTOMON,<cmd> */
void handle_operator_command(const char *cmd, const struct wto_queue *q) {
    char reply[120];

    if (strcmp(cmd, "STATS") == 0) {
        cmd_stats(q);
    } else {
        sprintf(reply, "WTOMON02I UNKNOWN CMD: %s", cmd);
        WTOQMSG(reply);
    }
}
