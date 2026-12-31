/* wtohndl.h - V3 */
#ifndef WTOHNDL_H
#define WTOHNDL_H

#include "wtoq.h"

/* C handler prototypes in wtohndl.c with explicit external ASM names */
void handle_init(const struct wto_queue *q) asm("HNDLINIT");
int handle_wto(const struct wto_slot *slot, unsigned short my_asid) asm("HNDLWTO");
int handle_operator_command(const char *cmd_buf) asm("HNDLCMD");

#endif /* WTOHNDL_H */
