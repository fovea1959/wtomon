#ifndef WTOHNDL_H
#define WTOHNDL_H

#include "wtoq.h"

/* C handler prototypes in wtohndl.c */
void handle_wto(const struct wto_slot *slot, unsigned short my_asid);
void handle_operator_command(const char *cmd_buf, const struct wto_queue *q);

#endif /* WTOHNDL_H */
