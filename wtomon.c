/*
 * wtomon.c - MVS 3.8j WTO Monitor Started Task
 * Version: V14
 */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "wtoq.h"
#include "wtohndl.h"

#define MODULE_VER      "V14"
#define WAIT_TIMEOUT_CS 100 /* 1.00 second in centiseconds */

static void drain_queue(struct wto_queue *q);

int main(int argc, char **argv)
{
    static const char eyecatcher[] = "WTOMON   " MODULE_VER " " __DATE__ " " __TIME__;
    struct wto_queue *q;
    char start_msg[128];
    char cmd_buf[WTOQ_MAX_CMD + 4];
    int rc;
    int stop_requested = 0;
    (void)eyecatcher;
    (void)argc;
    (void)argv;

    q = WTOQINIT();
    if (!q) {
        WTOQMSG("WTOMON99E FAILED TO INITIALIZE CSA WTO QUEUE");
        return 8;
    }

    handle_init(q);

    sprintf(start_msg, "WTOMON01I WTO MONITOR %s STARTED (ASID=%04X)",
            MODULE_VER, (unsigned int)q->stc_asid);
    WTOQMSG(start_msg);

    while (!stop_requested) {
        drain_queue(q);

        memset(cmd_buf, 0, sizeof(cmd_buf));
        rc = WTOQWAIT(cmd_buf, WTOQ_MAX_CMD, WAIT_TIMEOUT_CS);

        if (rc == WTOQ_WAIT_WORK) {
            drain_queue(q);
        } else if (rc == WTOQ_WAIT_MODIFY) {
            if (handle_operator_command(cmd_buf) != 0) {
                stop_requested = 1;
            }
        } else if (rc == WTOQ_WAIT_STOP) {
            stop_requested = 1;
        } else if (rc == WTOQ_WAIT_TIMEOUT) {
            drain_queue(q);
        } else {
            WTOQMSG("WTOMON98E UNEXPECTED WTOQWAIT RETURN CODE");
            stop_requested = 1;
        }
    }

    drain_queue(q);
    WTOQTERM(q);
    WTOQMSG("WTOMON02I WTO MONITOR STOPPED");
    return 0;
}

/*
 * drain_queue - Consume ready slots from the CSA ring buffer
 */
static void drain_queue(struct wto_queue *q)
{
    static const char eyecatcher[] = "WTODRAIN " MODULE_VER " " __DATE__ " " __TIME__;
    unsigned int idx;
    unsigned int next_idx;
    struct wto_slot local_slot;
    (void)eyecatcher;

    if (!q) {
        return;
    }

    while (1) {
        idx = q->read_idx;
        if (idx >= WTOQ_SLOTS) {
            idx = 0;
        }

        /* Slot is ready when seq (message length / ready flag) is non-zero */
        if (q->slots[idx].seq == 0) {
            break;
        }

        /* Copy slot out of CSA before acknowledging */
        memcpy(&local_slot, (const void *)&q->slots[idx], sizeof(local_slot));

        next_idx = (idx + 1) % WTOQ_SLOTS;
        WTOQACK(q, idx, next_idx);

        handle_wto(&local_slot, q->stc_asid);
    }
}
