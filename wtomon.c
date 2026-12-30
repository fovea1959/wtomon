#include <stdio.h>
#include "wtoq.h"
#include "wtohndl.h"

int main(void) {
    struct wto_queue *q;
    char cmd_buf[WTOQ_MAX_CMD];
    char start_msg[80];
    unsigned int idx;
    unsigned int next_idx;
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
            }
            next_idx = (idx + 1) & (WTOQ_SLOTS - 1);
            WTOQACK(q, idx, next_idx);
        }

        /* 2. Sleep until WTO arrives, F/P command issued, or timeout expires */
        rc = WTOQWAIT(cmd_buf, sizeof(cmd_buf), WAIT_TIMEOUT_CS);
        if (rc == WTOQ_WAIT_STOP) {
            /* Operator issued P WTOMON */
            break;
        } else if (rc == WTOQ_WAIT_MODIFY) {
            /* Operator issued F WTOMON,<cmd> */
            handle_operator_command(cmd_buf, q);
        } else if (rc == WTOQ_WAIT_TIMEOUT) {
            /* Timeout expired with no WTOs or commands - perform periodic work */
        }
    }

    WTOQMSG("WTOMON99I SHUTTING DOWN");
    WTOQTERM(q);
    return 0;
}
