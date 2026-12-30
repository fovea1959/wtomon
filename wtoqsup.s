WTOQSUP  TITLE 'WTOMON ASSEMBLER HELPERS - CSA QUEUE, WAIT, QEDIT'
*===================================================================*
* MODULE:  WTOQSUP (CALLED BY CC370 C CODE IN WTOMON STARTED TASK)  *
*                                                                   *
* EXACT C INTERFACES MATCHING WTOQ.H / WTOMON.C:                    *
*   1. struct wto_queue *WTOQINIT(void);                            *
*   2. void WTOQMSG(const char *msg);  (ISSUES WTO TO CONSOLE)      *
*   3. int  WTOQWAIT(char *cmd_buf, int max_len, int timeout_cs);   *
*      RETURNS: 1 = WTO WORK, 2 = MODIFY (F), 3 = STOP (P),         *
*               4 = TIMEOUT                                         *
*   4. void WTOQACK(struct wto_queue *q, unsigned int idx,          *
*                   unsigned int next_idx);                         *
*   5. void WTOQTERM(struct wto_queue *q);                          *
*                                                                   *
* CSA HEADER LAYOUT (8988 BYTES IN SP=241, ANCHORED AT CVTUSER):    *
*   +00 (4B): EYECATCHER 'WTOQ'                                     *
*   +04 (4B): STC_ASCB (0 = INACTIVE)                               *
*   +08 (4B): STC_ECB  (CROSS-MEMORY POST ECB IN CSA)               *
*   +12 (4B): WRITE_IDX (PRODUCER INDEX, 0..63)                     *
*   +16 (4B): READ_IDX  (CONSUMER INDEX, 0..63)                     *
*   +20 (4B): DROPPED   (DROPPED WTO COUNTER)                       *
*   +24 (2B): STC_ASID                                              *
*   +26 (2B): RESERVED                                              *
*   +28 (8960B): 64 * 140-BYTE RING BUFFER SLOTS                    *
*===================================================================*
WTOQSUP  CSECT
*
*-------------------------------------------------------------------*
* STRUCT WTO_QUEUE *WTOQINIT(VOID)                                  *
*-------------------------------------------------------------------*
         ENTRY WTOQINIT
WTOQINIT DS    0H
         STM   14,12,12(13)
         BALR  12,0
         USING *,12
         LA    11,SAVEAREA
         ST    13,4(,11)
         ST    11,8(,13)
         LR    13,11
*
         MODESET KEY=ZERO,MODE=SUP
*
         L     2,16                    R2 -> CVT (PSA+X'10')
         L     5,204(,2)               R5 -> CVTUSER (CVT+X'CC')
         LTR   5,5                     ALREADY ANCHORED?
         BZ    ALLOCNEW                NO, ALLOCATE NEW CSA BLOCK
         CLC   0(4,5),=CL4'WTOQ'       VALID EYECATCHER?
         BE    REUSECSA                YES, REUSE EXISTING BLOCK
*
ALLOCNEW DS    0H
         GETMAIN RU,LV=8988,SP=241     28B HEADER + 64 * 140B SLOTS
         LR    5,1                     R5 -> NEW CSA BLOCK
         LR    2,5
         L     3,=F'8988'
         SR    4,4
         SR    15,15
         MVCL  2,14                    ZERO ENTIRE CSA BLOCK
         MVC   0(4,5),=CL4'WTOQ'       SET EYECATCHER
         L     2,16                    R2 -> CVT
         ST    5,204(,2)               ANCHOR IN CVTUSER
         B     SETACTV
*
REUSECSA DS    0H
         XC    4(4,5),4(5)             PAUSE IEECVXIT POSTS FIRST
         XC    8(4,5),8(5)             CLEAR CSA WORK ECB
         L     10,12(,5)               SYNC READ_IDX TO WRITE_IDX
         ST    10,16(,5)               FLUSH STALE UNREAD MESSAGES
*
SETACTV  DS    0H
         ST    5,CSAPTR                SAVE CSA POINTER LOCALLY
         XC    8(4,5),8(5)             ENSURE CSA WORK ECB IS ZERO
         L     2,548                   PSAAOLD (CURRENT STC ASCB)
         MVC   24(2,5),36(2)           SAVE 2-BYTE ASID (ASCB+X'24')
         ST    2,4(,5)                 ACTIVATE STC_ASCB LAST
*
* INITIALIZE CONSOLE COMMUNICATIONS (EXTRACT + QEDIT)
         EXTRACT COMMADDR,FIELDS=COMM
         L     2,COMMADDR
         L     3,0(,2)                 R3 -> CONSOLE ECB
         ST    3,ECBLIST               ECBLIST[0] = CONSOLE ECB
         LA    3,8(,5)                 R3 -> CSA WORK ECB (CSA+8)
         ST    3,ECBLIST+4             ECBLIST[1] = CSA WORK ECB
         LA    3,TIMERECB              R3 -> TIMER ECB
         O     3,=X'80000000'          MARK END OF ECBLIST
         ST    3,ECBLIST+8             ECBLIST[2] = TIMER ECB (LAST)
*
         L     3,4(,2)                 R3 -> START CIB (COMCIBPT)
         LTR   3,3
         BZ    SETLIMIT
         LA    4,4(,2)                 R4 -> COMCIBPT
         QEDIT ORIGIN=(4),BLOCK=(3)    FREE START CIB
SETLIMIT DS    0H
         L     2,COMMADDR
         LA    4,4(,2)                 R4 -> COMCIBPT
         QEDIT ORIGIN=(4),CIBCTR=5     ALLOW UP TO 5 QUEUED CIBS
*
         MODESET KEY=NZERO,MODE=PROB
         LR    15,5                    RETURN CSA POINTER IN R15
         L     13,4(,13)
         L     14,12(,13)
         LM    0,12,20(13)
         BR    14
*
*-------------------------------------------------------------------*
* VOID WTOQMSG(CONST CHAR *MSG)                                     *
* ISSUES SINGLE-LINE OPERATOR WTO FROM C STRING                     *
*-------------------------------------------------------------------*
         ENTRY WTOQMSG
WTOQMSG  DS    0H
         STM   14,12,12(13)
         BALR  12,0
         USING *,12
         LA    11,SAVEAREA
         ST    13,4(,11)
         ST    11,8(,13)
         LR    13,11
*
         LTR   1,1                     VALID PARM LIST?
         BZ    WMSGEXIT
         L     7,0(,1)                 R7 -> NUL-TERMINATED C STRING
         LTR   7,7                     VALID STRING POINTER?
         BZ    WMSGEXIT
*
* COMPUTE STRING LENGTH UP TO 120 BYTES
         SR    6,6                     R6 = LENGTH COUNTER
WMSGLEN  DS    0H
         CLI   0(7),X'00'              END OF STRING?
         BE    WMSGGO
         LA    6,1(,6)
         LA    7,1(,7)
         CH    6,=H'120'               MAX WTO TEXT LENGTH
         BL    WMSGLEN
*
WMSGGO   DS    0H
         LTR   6,6                     EMPTY STRING?
         BZ    WMSGEXIT
         L     7,0(,1)                 RELOAD START OF C STRING
         MVC   WTOBUF+4(120),=CL120' ' PAD WTO BUFFER WITH SPACES
         LR    14,6
         BCTR  14,0                    LENGTH - 1 FOR EX MVC
         EX    14,CPYWTO               COPY MESSAGE TEXT
         LA    14,4(,6)                TOTAL WTO LENGTH = TEXT + 4
         STH   14,WTOBUF               STORE HALFWORD LENGTH
         XC    WTOBUF+2(2),WTOBUF+2    CLEAR MCSFLAGS
         WTO   MF=(E,WTOBUF)           WRITE TO OPERATOR CONSOLE
         B     WMSGEXIT
*
CPYWTO   MVC   WTOBUF+4(0),0(7)        EXECUTED TEXT COPY
*
WMSGEXIT DS    0H
         L     13,4(,13)
         LM    14,12,12(13)
         BR    14
*
*-------------------------------------------------------------------*
* INT WTOQWAIT(CHAR *CMD_BUF, INT MAX_LEN, INT TIMEOUT_CS)          *
* RETURNS: 1 = WTO WORK, 2 = MODIFY (F), 3 = STOP (P), 4 = TIMEOUT  *
*-------------------------------------------------------------------*
         ENTRY WTOQWAIT
WTOQWAIT DS    0H
         STM   14,12,12(13)
         BALR  12,0
         USING *,12
         LA    11,SAVEAREA
         ST    13,4(,11)
         ST    11,8(,13)
         LR    13,11
*
         L     7,0(,1)                 R7 -> CMD_BUF
         L     8,4(,1)                 R8 = MAX_LEN
         L     6,8(,1)                 R6 = TIMEOUT_CS
         L     5,CSAPTR                R5 -> CSA HEADER
         LTR   5,5
         BZ    RETSTOP
*
* CLEAR CSA ECB BEFORE CHECKING WRITE_IDX != READ_IDX (RACE-FREE)
         MODESET KEY=ZERO,MODE=SUP
         XC    8(4,5),8(5)             CLEAR CSA ECB BEFORE CHECK
         MODESET KEY=NZERO,MODE=PROB
*
         L     10,12(,5)               WRITE_IDX
         C     10,16(,5)               COMPARE WITH READ_IDX
         BNE   RETWORK                 MESSAGES ALREADY QUEUED
*
* CHECK IF A CONSOLE CIB IS ALREADY QUEUED
         L     2,COMMADDR
         L     3,4(,2)                 COMCIBPT
         LTR   3,3
         BNZ   PROCCIB
*
* ARM OPTIONAL STIMER TIMEOUT
         MVI   TMOACTV,X'00'
         XC    TIMERECB,TIMERECB
         LTR   6,6
         BNP   DOWAIT
         ST    6,TMODUR
         MVI   TMOACTV,X'01'
         STIMER REAL,TIMEXIT,BINTVL=TMODUR
*
DOWAIT   DS    0H
         MODESET KEY=ZERO,MODE=SUP     KEY 0 REQUIRED FOR KEY 0 ECBS
         WAIT  1,ECBLIST=ECBLIST       WAIT FOR WTO, CMD, OR TIMER
         MODESET KEY=NZERO,MODE=PROB
*
         CLI   TMOACTV,X'01'
         BNE   CHKWAKUP
         TM    TIMERECB,X'40'
         BO    CHKWAKUP
         TTIMER CANCEL                 CANCEL UNEXPIRED TIMER
*
CHKWAKUP DS    0H
         L     2,COMMADDR
         L     3,4(,2)                 COMCIBPT
         LTR   3,3
         BNZ   PROCCIB                 CONSOLE COMMAND ARRIVED
*
         TM    8(5),X'40'              DID CSA WORK ECB POST?
         BO    RETWORK                 YES, WTO ARRIVED
         L     10,12(,5)               CHECK WRITE_IDX != READ_IDX
         C     10,16(,5)
         BNE   RETWORK
*
         LA    15,4                    RETURN 4 (TIMEOUT)
         B     WAITEXIT
*
* PROCESS AND RELEASE CONSOLE CIB (MODIFY OR STOP)
PROCCIB  DS    0H
         LA    9,2                     DEFAULT = MODIFY (2)
         CLI   4(3),X'40'              CIBVERB == STOP (X'40')?
         BNE   CHKMOD
         LA    9,3                     RETURN 3 = STOP
         B     COPYCIB
CHKMOD   DS    0H
         CLI   4(3),X'44'              CIBVERB == MODIFY (X'44')?
         BE    COPYCIB
         LA    9,2                     TREAT OTHER VERBS AS MODIFY
*
COPYCIB  DS    0H
         LTR   7,7                     CMD_BUF PROVIDED?
         BZ    FREECIB
         LTR   8,8                     MAX_LEN > 0?
         BNP   FREECIB
         MVI   0(7),X'00'              DEFAULT EMPTY STRING
         LH    10,14(,3)               R10 = CIBDATLN (CIB+14)
         LTR   10,10
         BNP   FREECIB
         BCTR  8,0                     RESERVE 1 BYTE FOR NUL
         CR    10,8
         BNH   CIBLENOK
         LR    10,8
CIBLENOK DS    0H
         LTR   10,10
         BNP   FREECIB
         LR    14,10
         BCTR  14,0
         EX    14,CPYCIB               COPY CIBDATA (CIB+16)
         LA    14,0(10,7)
         MVI   0(14),X'00'             NUL-TERMINATE CMD_BUF
*
FREECIB  DS    0H
         L     2,COMMADDR
         LA    4,4(,2)                 R4 -> COMCIBPT
         MODESET KEY=ZERO,MODE=SUP
         QEDIT ORIGIN=(4),BLOCK=(3)    FREE PROCESSED CIB
         MODESET KEY=NZERO,MODE=PROB
         LR    15,9                    RETURN 2 (MODIFY) OR 3 (STOP)
         B     WAITEXIT
*
CPYCIB   MVC   0(0,7),16(3)            EXECUTED CIB DATA COPY
*
RETSTOP  DS    0H
         LA    15,3                    RETURN 3 (STOP)
         B     WAITEXIT
RETWORK  DS    0H
         LA    15,1                    RETURN 1 (WTO WORK)
WAITEXIT DS    0H
         L     13,4(,13)
         L     14,12(,13)
         LM    0,12,20(13)
         BR    14
*
*-------------------------------------------------------------------*
* VOID WTOQACK(STRUCT WTO_QUEUE *Q, UNSIGNED INT IDX,               *
*              UNSIGNED INT NEXT_IDX)                               *
* CLEARS SLOTS[IDX].SEQ AND UPDATES READ_IDX IN KEY 0 CSA           *
*-------------------------------------------------------------------*
         ENTRY WTOQACK
         ENTRY QTOQACK
WTOQACK  DS    0H
QTOQACK  DS    0H
         STM   14,12,12(13)
         BALR  12,0
         USING *,12
         LA    11,SAVEAREA
         ST    13,4(,11)
         ST    11,8(,13)
         LR    13,11
*
         LTR   1,1                     VALID PARM LIST?
         BZ    ACKEXIT
         L     5,0(,1)                 R5 -> STRUCT WTO_QUEUE
         LTR   5,5
         BZ    ACKEXIT
         L     6,4(,1)                 R6 = IDX (0..63)
         N     6,=F'63'                GUARD BOUNDS MODULO 64
         L     7,8(,1)                 R7 = NEXT_IDX (0..63)
         N     7,=F'63'                GUARD BOUNDS MODULO 64
*
* COMPUTE SLOT ADDRESS: CSA + 28 + (IDX * 140)
         MH    6,=H'140'               140 BYTES PER SLOT
         LA    6,28(6,5)               R6 -> Q->SLOTS[IDX]
*
         MODESET KEY=ZERO,MODE=SUP
         XC    0(4,6),0(6)             Q->SLOTS[IDX].SEQ = 0
         ST    7,16(,5)                Q->READ_IDX = NEXT_IDX
         MODESET KEY=NZERO,MODE=PROB
*
ACKEXIT  DS    0H
         L     13,4(,13)
         LM    14,12,12(13)
         BR    14
*
*-------------------------------------------------------------------*
* VOID WTOQTERM(STRUCT WTO_QUEUE *Q)                                *
* DEACTIVATE STC_ASCB ON SHUTDOWN SO IEECVXIT STOPS POSTING         *
*-------------------------------------------------------------------*
         ENTRY WTOQTERM
WTOQTERM DS    0H
         STM   14,12,12(13)
         BALR  12,0
         USING *,12
         LA    11,SAVEAREA
         ST    13,4(,11)
         ST    11,8(,13)
         LR    13,11
*
         L     5,CSAPTR
         LTR   5,5
         BZ    TERMEXIT
         MODESET KEY=ZERO,MODE=SUP
         XC    4(4,5),4(5)             CLEAR STC_ASCB TO STOP POSTS
         XC    8(4,5),8(5)             CLEAR CSA WORK ECB
         MODESET KEY=NZERO,MODE=PROB
TERMEXIT DS    0H
         L     13,4(,13)
         LM    14,12,12(13)
         BR    14
*
*-------------------------------------------------------------------*
* STIMER EXIT ROUTINE (RUNS ASYNCHRONOUSLY IN SUPERVISOR STATE)     *
*-------------------------------------------------------------------*
TIMEXIT  DS    0H
         STM   14,12,12(13)
         BALR  12,0
         USING *,12
         LA    11,TIMSAVE              SEPARATE SAVE AREA FOR EXIT
         ST    13,4(,11)
         ST    11,8(,13)
         LR    13,11
         POST  TIMERECB                WAKE UP MAIN TASK
         L     13,4(,13)
         LM    14,12,12(13)
         BR    14
*
*-------------------------------------------------------------------*
* DATA AREAS                                                        *
*-------------------------------------------------------------------*
SAVEAREA DS    18F
TIMSAVE  DS    18F
CSAPTR   DS    F
COMMADDR DS    F
         DS    0F
ECBLIST  DS    3F
TIMERECB DS    F
TMODUR   DS    F
TMOACTV  DS    X
         DS    0F
WTOBUF   DC    AL2(124,0)
         DC    CL120' '
         LTORG
         END   WTOQSUP
