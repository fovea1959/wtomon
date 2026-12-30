/* wtoq.h - Shared CSA Ring Buffer and Operator Command Definitions */
#ifndef WTOQ_H
#define WTOQ_H

#define WTOQ_SLOTS      64
#define WTOQ_MAX_TEXT   126
#define WTOQ_MAX_CMD    126

/* Named return codes for WTOQWAIT() */
enum wtoq_wait_rc {
    WTOQ_WAIT_WTO     = 0,  /* Queued WTO arrived in CSA ring buffer */
    WTOQ_WAIT_STOP    = 1,  /* Operator issued P (STOP) command      */
    WTOQ_WAIT_MODIFY  = 2,  /* Operator issued F (MODIFY) command    */
    WTOQ_WAIT_TIMEOUT = 3   /* Timeout interval expired              */
};

struct wto_slot {
    unsigned short seq;                 /* Non-zero when slot is ready */
    unsigned short text_len;            /* Length of message text      */
    unsigned short desc_codes;          /* Descriptor codes (2 bytes)  */
    unsigned short route_codes;         /* Routing codes (2 bytes)     */
    char           text[WTOQ_MAX_TEXT]; /* EBCDIC message text         */
    unsigned short asid;                /* Issuer 2-byte ASID          */
};

struct wto_queue {
    char            eye[4];             /* "WTOQ"                      */
    unsigned int    stc_ascb;           /* Started Task ASCB address   */
    unsigned int    stc_ecb;            /* Started Task Work ECB addr  */
    unsigned int    write_idx;          /* Next slot index (CS updated)*/
    unsigned int    read_idx;           /* Consumer slot index         */
    unsigned int    dropped;            /* Count of dropped messages   */
    unsigned short  stc_asid;           /* Started Task 2-byte ASID    */
    unsigned short  pad;                /* Keep 28-byte header aligned */
    struct wto_slot slots[WTOQ_SLOTS];
};

/* User-implemented handlers in wtohndl.c */
void handle_wto(const struct wto_slot *msg, unsigned short my_asid);
void handle_operator_command(const char *cmd, const struct wto_queue *q);

/* Assembler helpers in wtoqsup.s */
extern struct wto_queue *WTOQINIT(void);
extern int               WTOQWAIT(char *cmd_buf, int max_len, int timeout_cs);
extern void              WTOQTERM(struct wto_queue *q);
extern void              WTOQMSG(const char *msg);

#endif
