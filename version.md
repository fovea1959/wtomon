• wtoq.h: wtoq-v5.h (28-byte struct wto_queue header + 64 × 140-byte struct wto_slot = 8,988-byte CSA layout)
• wtohndl.h: wtohndl-v2.h (const struct wto_slot * and const struct wto_queue * prototypes)
• wtoqsup.s: WTOQSUP-V19.S (DSECT-mapped CSA helpers with L 14,12(,13) + LM 0,12,20(13) epilogues and LH/STH ASID load)
• ieecvxit.s: ieecvxit-v28.s (DSECT-mapped EXITPARM, WTOQHDR, and WTOSLOT exit — note: still has MVC WSLASID,36(2) if you haven't updated it yet)
• wtomon.c: Updated wtomon.c calling WTOQACK(q, idx, next_idx)
• wtohndl.c: Your active wtohndl.c with extract_text() and F WTOMON,STATS
