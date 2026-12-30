#include <stdio.h>
#include <string.h>

#include <mvs/wto.h>

#include "wtoq.h"
#include "wtohndl.h"

static unsigned int wto_processed = 0;
static unsigned int wto_self_suppressed = 0;

static unsigned int verbose = 0;

/* Copy slot text into a NUL-terminated buffer with trailing spaces trimmed */
static unsigned int extract_text(const struct wto_slot *msg,
                                 char *out,
                                 unsigned int out_size) {
    unsigned int len;

    if (!msg || !out || out_size == 0) {
        return 0;
    }

    len = msg->seq;
    if (len > WTOQ_TEXT_MAX) {
        len = WTOQ_TEXT_MAX;
    }
    if (len >= out_size) {
        len = out_size - 1;
    }

    memcpy(out, msg->text, len);

    while (len > 0 && out[len - 1] == ' ') {
        len--;
    }
    out[len] = '\0';

    return len;
}

/* Called for every intercepted WTO */
void handle_wto(const struct wto_slot *msg, unsigned short my_asid) {
    char text[WTOQ_TEXT_MAX + 1];
    char reply[WTOQ_TEXT_MAX + 1];
    
    /* Suppress messages emitted by our own Started Task to avoid loops */
    if (msg->asid == my_asid) {
        wto_self_suppressed++;
        return;
    }

    if (verbose) {
        snprintf(reply, sizeof(reply)-1, "WTOMON12I got %d bytes", msg->seq);
        WTOQMSG(reply);
        if (msg->seq > 0) {
          wtodumpf(msg->text, sizeof(msg->text), "WTOMON012I");
        }
    }

    wto_processed++;
    // int len = extract_text(msg, text, sizeof(text));
    
    /* Detect VTAM initialization complete (IST020I) */
    if (msg->seq >= 7 && strncmp(msg->text, "IST020I", 7) == 0) {
        WTOQMSG("WTOMON10I DETECTED VTAM INITIALIZATION (IST020I)");
        /* Trigger any follow-up action here */
        return;
    }

    if (msg->seq >= 7 && strncmp(msg->text, "IEE136I", 7) == 0) {
        WTOQMSG("WTOMON11I D T response");
        /* Trigger any follow-up action here */
        return;
    }
    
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
    } else if (strcmp(cmd, "VERBOSE") == 0) {
        verbose = 1;
        WTOQMSG ("WTOMON02I VERBOSE on");
    } else if (strcmp(cmd, "QUIET") == 0) {
        verbose = 0;
        WTOQMSG ("WTOMON03I VERBOSE off");
    } else {
        sprintf(reply, "WTOMON02I UNKNOWN CMD: %s", cmd);
        WTOQMSG(reply);
    }
}
