#include <stdio.h>
#include "wtoq.h"

/* Default wait timeout in hundredths of a second (500 = 5.00s, 0 = forever) */
#define WAIT_TIMEOUT_CS 500

/* Stub routine called when operator issues: F WTOMON,<cmd> */
void handle_operator_command(const char *cmd) {
    char reply[120];
    sprintf(reply, "WTOMON02I RECEIVED CMD: %s", cmd);
    WTOQMSG(reply);
}

int main(void) {
    struct wto_queue *q;
    char cmd_buf[WTOQ_MAX_CMD];
    char start_msg[80];
    unsigned int idx;
    int rc;

    q = WTOQINIT();
    if (!q) {
        return 8;
    }

    sprintf(start_msg, "WTOMON01I ACTIVE ON ASID=%04X", q->stc_asid);
    WTOQMSG(start_msg);

    while (1) {
        /* 1. Drain all ready WTO slots in the CSA ring buffer */
        while (q->read_idx != q->write_idx) {
            idx = q->read_idx;
            if (q->slots[idx].seq != 0) {
                handle_wto(&q->slots[idx], q->stc_asid);
                q->slots[idx].seq = 0;
            }
            q->read_idx = (idx + 1) & (WTOQ_SLOTS - 1);
        }

        /* 2. Sleep until WTO arrives, F/P command issued, or timeout expires */
        rc = WTOQWAIT(cmd_buf, sizeof(cmd_buf), WAIT_TIMEOUT_CS);
        if (rc == 1) {
            /* Operator issued P WTOMON */
            break;
        } else if (rc == 2) {
            /* Operator issued F WTOMON,<cmd> */
            handle_operator_command(cmd_buf);
        } else if (rc == 3) {
            /* Timeout expired with no WTOs or commands - perform periodic work */
        }
    }

    WTOQMSG("WTOMON99I SHUTTING DOWN");
    WTOQTERM(q);
    return 0;
}
