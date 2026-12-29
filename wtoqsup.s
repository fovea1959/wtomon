         TITLE 'WTOQSUP - CSA QUEUE, ASID, CMD, AND TIMEOUT HELPER'
WTOQSUP  CSECT
*
*---------------------------------------------------------------------*
* struct wto_queue *WTOQINIT(void)                                   *
*   ALLOCATES CSA (SP=241), STORES ASCB & ASID, ENABLES MODIFY (F)    *
*---------------------------------------------------------------------*
         ENTRY WTOQINIT
WTOQINIT DS    0H
         STM   14,12,12(13)
         BALR  12,0
         USING *,12
*
         MODESET KEY=ZERO,MODE=SUP
*
* ALLOCATE 8732 BYTES IN CSA (SP=241): 28B HEADER + 64 * 136B SLOTS
         GETMAIN RU,LV=8732,SP=241
         LR    5,1                     R5 -> NEW CSA BLOCK
         LR    2,5
         L     3,=F'8732'
         SR    4,4
         SR    15,15
         MVCL  2,14                    ZERO ENTIRE CSA BLOCK
*
         MVC   0(4,5),=CL4'WTOQ'       SET EYECATCHER
         L     2,548                   PSAAOLD (OUR ASCB)
         ST    2,4(,5)                 SAVE STC_ASCB
         MVC   24(2,5),36(2)           SAVE 2-BYTE ASID (ASCB+X'24')
         LA    2,WORKECB
         ST    2,8(,5)                 SAVE STC_ECB
*
* PUBLISH CSA POINTER IN CVTUSER (CVT+X'CC')
         L     2,16                    R2 -> CVT
         ST    5,204(,2)               STORE INTO CVTUSER
*
* EXTRACT CONSOLE COMMUNICATIONS AREA (COMECBPT + COMCIBPT)
         EXTRACT COMMADDR,FIELDS=COMM
         L     2,COMMADDR
         L     3,0(,2)                 R3 -> COMECBPT
         ST    3,ECBLIST               ECB 1: CONSOLE STOP/MODIFY
         LA    3,WORKECB
         ST    3,ECBLIST+4             ECB 2: CSA WTO QUEUE WORK
         LA    3,TIMERECB
         ST    3,ECBLIST+8             ECB 3: STIMER TIMEOUT
         OI    ECBLIST+8,X'80'         MARK END OF ECBLIST
*
* FREE INITIAL START CIB (IF PRESENT) AND ENABLE MODIFY (CIBCTR=1)
         LA    4,4(,2)                 R4 -> COMCIBPT POINTER WORD
         L     3,0(,4)                 R3 -> FIRST CIB
         LTR   3,3
         BZ    SETCIBCT
         QEDIT ORIGIN=(4),BLOCK=(3)    FREE START CIB
SETCIBCT DS    0H
         QEDIT ORIGIN=(4),CIBCTR=1     ALLOW 1 QUEUED MODIFY COMMAND
*
         MODESET KEY=NZERO,MODE=PROB
*
         LR    15,5                    RETURN CSA POINTER TO C
         L     14,12(,13)
         LM    0,12,20(13)
         BR    14
*
*---------------------------------------------------------------------*
* int WTOQWAIT(char *cmd_buf, int max_len, int timeout_cs)            *
*   TIMEOUT_CS: HUNDREDTHS OF A SECOND (<= 0 MEANS WAIT FOREVER)      *
*   RETURNS: 0 = WTO QUEUED, 1 = STOP (P), 2 = MODIFY (F), 3 = TIMEOUT*
*---------------------------------------------------------------------*
         ENTRY WTOQWAIT
WTOQWAIT DS    0H
         STM   14,12,12(13)
         BALR  12,0
         USING *,12
         LM    6,8,0(1)                R6=CMD_BUF, R7=MAX_LEN, R8=TMO
*
* FIRST CHECK IF A CIB IS ALREADY QUEUED BEFORE SLEEPING
         L     2,COMMADDR
         LA    4,4(,2)                 R4 -> COMCIBPT
         L     3,0(,4)                 R3 -> CURRENT CIB
         LTR   3,3
         BNZ   PROCCIB
*
         XC    WORKECB,WORKECB         CLEAR WORK ECB
         XC    TIMERECB,TIMERECB       CLEAR TIMER ECB
         MVI   TMOACTV,X'00'           FLAG TIMER INACTIVE
*
         LTR   8,8                     IS TIMEOUT_CS > 0?
         BNP   DOWAIT                  NO, SKIP STIMER
         ST    8,TIMINTVL              STORE BINTVL (1/100 SEC UNITS)
         MVI   TMOACTV,X'01'           FLAG TIMER ACTIVE
         STIMER REAL,TIMEXIT,BINTVL=TIMINTVL
*
DOWAIT   DS    0H
         WAIT  1,ECBLIST=ECBLIST       WAIT FOR WTO, CMD, OR TIMEOUT
*
* CANCEL PENDING TIMER IF IT WAS SET AND DID NOT EXPIRE
         CLI   TMOACTV,X'01'
         BNE   CHKWAKUP
         TM    TIMERECB,X'40'          DID TIMER POST?
         BO    CHKWAKUP                YES, ALREADY FIRED
         TTIMER CANCEL                 CANCEL UNEXPIRED STIMER
*
CHKWAKUP DS    0H
         L     2,COMMADDR
         LA    4,4(,2)                 R4 -> COMCIBPT
         L     3,0(,4)                 R3 -> CURRENT CIB
         LTR   3,3
         BNZ   PROCCIB                 CONSOLE COMMAND ARRIVED
*
         TM    WORKECB,X'40'           DID WTO WORK ECB POST?
         BO    RETWORK                 YES, PRIORITIZE QUEUED WTOS
*
         TM    TIMERECB,X'40'          DID STIMER EXPIRE?
         BO    RETTMO                  YES, RETURN TIMEOUT (3)
         B     RETWORK
*
* PROCESS CIB: +4 = CIBVERB (X'40'=STOP, X'44'=MODIFY)
PROCCIB  DS    0H
         CLI   4(3),X'40'              IS IT STOP (P)?
         BE    RETSTOP
         CLI   4(3),X'44'              IS IT MODIFY (F)?
         BNE   FREECIB                 UNKNOWN CIB, FREE AND CONTINUE
*
* COPY MODIFY COMMAND TEXT INTO C BUFFER AND NULL-TERMINATE
         LTR   6,6                     IS CMD_BUF NULL?
         BZ    FREECIB
         SH    7,=H'1'                 LEAVE SPACE FOR NULL TERMINATOR
         BNP   FREECIB
         LH    8,14(,3)                CIBDATLN (LENGTH OF F TEXT)
         LTR   8,8
         BNP   EMPTYCMD
         CR    8,7
         BNH   CMDLENOK
         LR    8,7                     TRUNCATE TO MAX_LEN - 1
CMDLENOK DS    0H
         BCTR  8,0                     DECREMENT FOR EX MVC
         EX    8,COPYCMD
         LA    9,1(8,6)                POINT PAST COPIED CHARS
         MVI   0(9),X'00'              NULL-TERMINATE C STRING
         B     FREEMOD
EMPTYCMD DS    0H
         MVI   0(6),X'00'
FREEMOD  DS    0H
         QEDIT ORIGIN=(4),BLOCK=(3)    FREE MODIFY CIB
         LA    15,2                    RETURN 2 (MODIFY COMMAND)
         B     WAITEXIT
*
COPYCMD  MVC   0(0,6),16(3)            EXECUTED COPY FROM CIBDATA
*
FREECIB  DS    0H
         QEDIT ORIGIN=(4),BLOCK=(3)
RETWORK  DS    0H
         SR    15,15                   RETURN 0 (WTO QUEUED)
         B     WAITEXIT
*
RETSTOP  DS    0H
         QEDIT ORIGIN=(4),BLOCK=(3)    FREE STOP CIB
         LA    15,1                    RETURN 1 (STOP REQUESTED)
         B     WAITEXIT
*
RETTMO   DS    0H
         LA    15,3                    RETURN 3 (TIMEOUT EXPIRED)
*
WAITEXIT DS    0H
         L     14,12(,13)
         LM    0,12,20(13)
         BR    14
*
*---------------------------------------------------------------------*
* STIMER ASYNCHRONOUS EXIT ROUTINE (POSTS TIMERECB)                   *
*---------------------------------------------------------------------*
TIMEXIT  DS    0H
         STM   14,12,12(13)
         LR    12,15
         USING TIMEXIT,12
         POST  TIMERECB,0
         LM    14,12,12(13)
         BR    14
         DROP  12
*
*---------------------------------------------------------------------*
* void WTOQMSG(const char *msg)                                       *
*---------------------------------------------------------------------*
         ENTRY WTOQMSG
WTOQMSG  DS    0H
         STM   14,12,12(13)
         BALR  12,0
         USING *,12
         L     2,0(,1)                 R2 -> NULL-TERMINATED STRING
         SR    3,3                     COUNT LENGTH
STRLOOP  DS    0H
         CLI   0(2),X'00'
         BE    STRDONE
         CH    3,=H'120'
         BNL   STRDONE
         LA    2,1(,2)
         LA    3,1(,3)
         B     STRLOOP
STRDONE  DS    0H
         LTR   3,3
         BZ    MSGRET
         L     2,0(,1)                 RESTORE STRING START
         LA    4,4(,3)                 LL = TEXT LEN + 4
         STH   4,WTOBUF
         XC    WTOBUF+2(2),WTOBUF+2    MCS FLAGS = 0
         BCTR  3,0
         EX    3,COPYWTO
         WTO   MF=(E,WTOBUF)
MSGRET   DS    0H
         LM    14,12,12(13)
         BR    14
*
COPYWTO  MVC   WTOBUF+4(0),0(2)
*
*---------------------------------------------------------------------*
* void WTOQTERM(struct wto_queue *q)                                  *
*---------------------------------------------------------------------*
         ENTRY WTOQTERM
WTOQTERM DS    0H
         STM   14,12,12(13)
         BALR  12,0
         USING *,12
         L     5,0(,1)                 R5 -> CSA BLOCK
*
         MODESET KEY=ZERO,MODE=SUP
         L     2,16                    R2 -> CVT
         XC    204(4,2),204(2)         UNPUBLISH CVTUSER
         STIMER WAIT,BINTVL==F'50'     0.5S DRAIN FOR IN-FLIGHT EXITS
         FREEMAIN RU,LV=8732,A=(5),SP=241
         MODESET KEY=NZERO,MODE=PROB
*
         LM    14,12,12(13)
         BR    14
*
WORKECB  DC    F'0'
TIMERECB DC    F'0'
TIMINTVL DC    F'0'
COMMADDR DC    F'0'
ECBLIST  DC    3F'0'
TMOACTV  DC    X'00'
         DS    0H
WTOBUF   DC    H'0',H'0',CL122' '
         LTORG
         END   WTOQSUP
