#ifndef WTOQ_H
#define WTOQ_H

/* Ring buffer geometry (must match IEECVXIT and WTOQSUP.S) */
#define WTOQ_SLOTS        64
#define WTOQ_TEXT_MAX     128
#define WTOQ_MAX_CMD      128
#define WAIT_TIMEOUT_CS   500   /* 5 seconds (500 centiseconds) */

/* Return codes from WTOQWAIT() */
#define WTOQ_WAIT_WORK    1
#define WTOQ_WAIT_MODIFY  2
#define WTOQ_WAIT_STOP    3
#define WTOQ_WAIT_TIMEOUT 4

/* Single 136-byte ring buffer slot in CSA (SP=241) */
struct wto_slot {
    unsigned int  seq;                  /* +00: Message length / ready flag */
    unsigned int  flags;                /* +04: WQE routing/desc flags      */
    char          text[WTOQ_TEXT_MAX];  /* +08: Message text (128 bytes)    */
};

/* 8732-byte CSA control block anchored at CVTUSER (CVT+0xCC) */
struct wto_queue {
    char             eye[4];            /* +00: "WTOQ"                      */
    void            *stc_ascb;          /* +04: Target ASCB (0 = inactive)  */
    unsigned int     stc_ecb;           /* +08: Cross-Memory ECB in CSA     */
    unsigned int     write_idx;         /* +12: Producer index (0..63)      */
    unsigned int     read_idx;          /* +16: Consumer index (0..63)      */
    unsigned int     drop_cnt;          /* +20: Dropped WTO counter         */
    unsigned short   stc_asid;          /* +24: Started task ASID           */
    unsigned short   reserved;          /* +26: Reserved alignment padding  */
    struct wto_slot  slots[WTOQ_SLOTS]; /* +28: 64 * 136 = 8704 bytes       */
};

/* Assembler helper prototypes in WTOQSUP.S */
struct wto_queue *WTOQINIT(void);
void WTOQMSG(const char *msg);
int  WTOQWAIT(char *cmd_buf, int max_len, int timeout_cs);
void WTOQTERM(struct wto_queue *q);

#endif /* WTOQ_H */
