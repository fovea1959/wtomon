/* wtohndl.c - V14 */
#include <stdio.h>
#include <string.h>

#include <mvs/wto.h>

#include "wtoq.h"
#include "wtohndl.h"

#define MODULE_VER "V14"

static const struct wto_queue *saved_q = NULL;

static unsigned int wto_processed = 0;
static unsigned int wto_self_suppressed = 0;
static unsigned int verbose = 0;

/* Non-static helpers with explicit 8-char ASM names (avoids cc370 static ,F<n> bug) */
unsigned int extract_text(const struct wto_slot *msg,
                          char *out,
                          unsigned int out_size) asm("HNDLEXTR");
void cmd_stats(void) asm("HNDLSTAT");

/* Initialize handler state with the CSA queue pointer */
void handle_init(const struct wto_queue *q) {
    static const char eyecatcher[] = ">>> WTOHNDL-" MODULE_VER " HNDLINIT / handle_init <<<";
    (void)eyecatcher;

    saved_q = q;
}

/* Copy slot text into a NUL-terminated buffer with trailing spaces trimmed */
unsigned int extract_text(const struct wto_slot *msg,
                          char *out,
                          unsigned int out_size) {
    static const char eyecatcher[] = ">>> WTOHNDL-" MODULE_VER " HNDLEXTR / extract_text <<<";
    unsigned int len;

    (void)eyecatcher;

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
int handle_wto(const struct wto_slot *msg, unsigned short my_asid) {
    static const char eyecatcher[] = ">>> WTOHNDL-" MODULE_VER " HNDLWTO / handle_wto <<<";
    char text[WTOQ_TEXT_MAX + 1];
    char reply[WTOQ_TEXT_MAX + 1];

    (void)eyecatcher;
    (void)text;

    /* Suppress messages emitted by our own Started Task to avoid loops */
    if (msg->asid == my_asid) {
        wto_self_suppressed++;
        return 0;
    }

    if (verbose) {
        snprintf(reply, sizeof(reply) - 1, "WTOMON12I got %d bytes", msg->seq);
        WTOQMSG(reply);
        if (msg->seq > 0) {
            wtodumpf(msg->text, sizeof(msg->text), "WTOMON012I");
        }
    }

    wto_processed++;
    /* int len = extract_text(msg, text, sizeof(text)); */

    /* Detect VTAM initialization complete (IST020I) */
    if (msg->seq >= 7 && strncmp(msg->text, "IST020I", 7) == 0) {
        WTOQMSG("WTOMON10I DETECTED VTAM INITIALIZATION (IST020I)");
        return 0;
    }

    if (msg->seq >= 7 && strncmp(msg->text, "IEE111I", 7) == 0) {
        snprintf(reply, sizeof(reply) - 1, "got IEE111I flags=%08X", msg->flags);
        WTOQMSG(reply);
        return 0;
    }

    if (msg->seq >= 7 && strncmp(msg->text, "IEE136I", 7) == 0) {
        WTOQMSG("WTOMON11I D T response");
        return 0;
    }

    return 0;
}

/* Format and emit queue/handler statistics via WTO */
void cmd_stats(void) {
    static const char eyecatcher[] = ">>> WTOHNDL-" MODULE_VER " HNDLSTAT / cmd_stats <<<";
    char reply[120];
    unsigned int pending = 0;
    unsigned int dropped = 0;

    (void)eyecatcher;

    if (saved_q) {
        pending = (saved_q->write_idx - saved_q->read_idx) & (WTOQ_SLOTS - 1);
        dropped = saved_q->dropped;
    }

    sprintf(reply,
            "WTOMON03I STATS (WTOHNDL-" MODULE_VER "): PROC=%u SELF=%u DROP=%u PEND=%u/%u",
            wto_processed,
            wto_self_suppressed,
            dropped,
            pending,
            (unsigned int)WTOQ_SLOTS);
    WTOQMSG(reply);
}

/* Called when operator issues: F WTOMON,<cmd> */
int handle_operator_command(const char *cmd) {
    static const char eyecatcher[] = ">>> WTOHNDL-" MODULE_VER " HNDLCMD / handle_operator_command <<<";
    char reply[120];

    (void)eyecatcher;

    if (strcmp(cmd, "STATS") == 0) {
        cmd_stats();
    } else if (strcmp(cmd, "VERBOSE") == 0) {
        verbose = 1;
        WTOQMSG("WTOMON02I VERBOSE on");
    } else if (strcmp(cmd, "QUIET") == 0) {
        verbose = 0;
        WTOQMSG("WTOMON03I VERBOSE off");
    } else {
        sprintf(reply, "WTOMON02I UNKNOWN CMD: %s", cmd);
        WTOQMSG(reply);
    }
    return 0;
}
