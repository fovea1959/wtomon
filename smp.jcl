//MVSMON  JOB  (SMP),
//             'WTOMON IEECVXIT',
//             CLASS=A,
//             MSGCLASS=X,
//             MSGLEVEL=0, // (1,1),
//             REGION=4096K
//*********************************************************************
//ADD1    EXEC PGM=IEBUPDTE,PARM=NEW
//SYSPRINT DD  SYSOUT=*
//SYSUT2   DD  DISP=SHR,DSN=SYS1.UMODSRC
//SYSIN    DD  DATA,DLM='><'
./ ADD NAME=IEECVXIT
IEECVXIT TITLE 'MVS 3.8J WTO EXIT - RING BUFFER ENQUEUE AND XM POST'
*===================================================================*
* MODULE:  IEECVXIT (LPA REENTRANT COMMUNICATIONS EXIT FOR MVS 3.8J)  *
* PURPOSE:                                                          *
*   1. SUPPRESS OR ALTER ROUTING/DESCRIPTOR CODES VIA STATIC RULES. *
*   2. ISSUE AUTOMATIC CONSOLE COMMANDS / WTOR REPLIES VIA SVC 34.  *
*   3. ENQUEUE SURVIVING WTOS INTO 64-SLOT CSA RING BUFFER (SP=241).*
*   4. NOTIFY STARTED TASK (WTOMON) VIA REENTRANT CROSS-MEMORY POST.*
*                                                                   *
* MVS 3.8J IEECVXIT ENTRY INTERFACE (IEAVVWTO):                     *
*   R1  -> FULLWORD PARAMETER LIST:                                 *
*          +00 (4B): POINTER TO WQE (WTO QUEUE ELEMENT)             *
*   R13 -> 72-BYTE CALLER SAVE AREA                                 *
*   R14 -> RETURN ADDRESS IN IEAVVWTO                               *
*   R15 -> ENTRY POINT ADDRESS OF IEECVXIT                          *
*                                                                   *
* MVS 3.8J WQE OFFSETS (IHAWQE):                                    *
*   +16 (4B): WQEXA / ROUTING & DESCRIPTOR FLAGS (MCSFLAG/DESC)     *
*   +26 (2B): WQETXTLN (HALFWORD LENGTH OF MESSAGE TEXT)            *
*   +28 (NB): WQETXT   (MESSAGE TEXT)                               *
*===================================================================*
IEECVXIT CSECT
         STM   14,12,12(13)            SAVE CALLER REGISTERS
         BALR  12,0                    ESTABLISH BASE REGISTER
         USING *,12
*
         LTR   1,1                     VALID R1 PARMLIST POINTER?
         BZ    EXIT                    NO, RETURN IMMEDIATELY
         L     6,0(,1)                 R6 -> WQE DIRECTLY (0(,1))
         LTR   6,6                     VALID WQE ADDRESS?
         BZ    EXIT                    NO, RETURN IMMEDIATELY
*
*-------------------------------------------------------------------*
* STEP 1: CHECK STATIC SUPPRESSION AND AUTO-REPLY RULES             *
*-------------------------------------------------------------------*
         LA    7,28(,6)                R7 -> MESSAGE TEXT (WQETXT)
         LH    8,26(,6)                R8 = TEXT LENGTH (WQETXTLN)
         CH    8,=H'4'                 AT LEAST 4 CHARS FOR MSGID?
         BL    ENQUEUE                 TOO SHORT, PASS TO QUEUE
         CH    8,=H'128'               CLAMP LENGTH TO 128 BYTES
         BNH   LENOK
         LH    8,=H'128'
LENOK    DS    0H
*
         LA    9,RULETBL               R9 -> STATIC RULE TABLE
RULELOOP DS    0H
         CLI   0(9),X'FF'              END OF TABLE?
         BE    ENQUEUE                 NO MATCH, PROCEED TO ENQUEUE
         SR    10,10
         IC    10,1(,9)                R10 = PREFIX LENGTH
         LTR   10,10                   VALID LENGTH > 0?
         BNP   NEXTRULE
         BCTR  10,0                    DECREMENT FOR EX CLC
         EX    10,CMPRULE              MATCH MESSAGE ID PREFIX?
         BE    RULEHIT                 YES, APPLY RULE ACTION
NEXTRULE DS    0H
         LA    9,24(,9)                NEXT 24-BYTE RULE ENTRY
         B     RULELOOP
*
CMPRULE  CLC   0(0,7),2(9)             EXECUTED PREFIX COMPARE
*
RULEHIT  DS    0H
         TM    0(9),X'80'              SUPPRESS DISPLAY FLAG?
         BNO   CHKCMD
         OI    16(6),X'10'             MARK WQE SUPPRESSED
CHKCMD   DS    0H
         TM    0(9),X'40'              AUTO-COMMAND FLAG?
         BNO   RULEDONE
         CLI   10(9),C' '              COMMAND PRESENT?
         BE    RULEDONE
         BAL   11,ISSUECMD             ISSUE COMMAND VIA SVC 34
RULEDONE DS    0H
         TM    0(9),X'20'              SKIP QUEUE FORWARDING?
         BO    EXIT                    YES, DO NOT ENQUEUE
*
*-------------------------------------------------------------------*
* STEP 2: ENQUEUE WTO INTO CSA RING BUFFER IF WTOMON IS ACTIVE      *
*-------------------------------------------------------------------*
ENQUEUE  DS    0H
         L     2,16                    R2 -> CVT (PSA+X'10')
         L     5,204(,2)               R5 -> CVTUSER (CVT+X'CC')
         LTR   5,5                     IS CSA QUEUE ALLOCATED?
         BZ    EXIT                    NO, STC NOT RUNNING
         CLC   0(4,5),=CL4'WTOQ'       VERIFY EYECATCHER
         BNE   EXIT                    INVALID POINTER, ABORT
*
         L     3,4(,5)                 R3 = STC_ASCB
         LTR   3,3                     IS WTOMON CURRENTLY ACTIVE?
         BZ    EXIT                    NO, SKIP ENQUEUE AND POST
*
* CLAIM NEXT RING BUFFER SLOT ATOMICALLY USING COMPARE-AND-SWAP (CS)
CLAIMLP  DS    0H
         L     10,12(,5)               R10 = CURRENT HEAD_IDX
         L     11,16(,5)               R11 = CURRENT TAIL_IDX
         LR    14,10
         LA    14,1(,14)               NEXT HEAD = HEAD + 1
         N     14,=F'63'               WRAP MODULO 64
         CR    14,11                   IS RING BUFFER FULL?
         BE    RINGFULL                YES, INCREMENT DROP COUNTER
         CS    10,14,12(5)             ATOMICALLY ADVANCE HEAD_IDX
         BNE   CLAIMLP                 CONTENTION, RETRY
*
* COMPUTE SLOT ADDRESS: CSA + 28 + (R10 * 136)
         LR    14,10
         MH    14,=H'136'              SLOT OFFSET
         LA    15,28(14,5)             R15 -> TARGET SLOT IN CSA
*
* POPULATE SLOT HEADER AND MESSAGE TEXT
         ST    8,0(,15)                STORE MESSAGE LENGTH
         MVC   4(4,15),16(6)           COPY WQE ROUTING/DESC FLAGS
         XC    8(128,15),8(15)         CLEAR 128-BYTE TEXT BUFFER
         LTR   8,8                     NON-ZERO LENGTH?
         BNP   POSTSTC
         LR    14,8
         BCTR  14,0                    LENGTH - 1 FOR EX MVC
         EX    14,CPYTEXT              COPY WTO TEXT INTO CSA SLOT
         B     POSTSTC
*
CPYTEXT  MVC   8(0,15),0(7)            EXECUTED TEXT COPY
*
RINGFULL DS    0H
         L     10,20(,5)               LOAD DROP_CNT
         LA    11,1(,10)
         CS    10,11,20(5)             INCREMENT DROP_CNT ATOMICALLY
         BNE   RINGFULL
         B     EXIT
*
*-------------------------------------------------------------------*
* STEP 3: WAKE UP WTOMON VIA REENTRANT CROSS-MEMORY POST            *
*-------------------------------------------------------------------*
POSTSTC  DS    0H
         L     3,4(,5)                 RELOAD STC_ASCB
         LTR   3,3                     STILL ACTIVE?
         BZ    EXIT                    NO, SKIP POST
         LA    1,20(,13)               SCRATCH WORDS IN SAVE AREA
         MVC   0(POSTLLEN,1),POSTL     COPY MF=L TEMPLATE
         LA    2,8(,5)                 R2 -> STC_ECB IN CSA (CSA+8)
         POST  (2),0,ASCB=(3),ERRET=POSTERR,MF=(E,(1))
         B     EXIT
*
*-------------------------------------------------------------------*
* STANDALONE ERRET ROUTINE FOR CROSS-MEMORY POST                    *
*-------------------------------------------------------------------*
POSTERR  DS    0H
         BR    14                      RETURN DIRECTLY TO POST SVC
*
*-------------------------------------------------------------------*
* SUBROUTINE: ISSUE CONSOLE COMMAND VIA SVC 34                      *
*-------------------------------------------------------------------*
ISSUECMD DS    0H
         LA    1,36(,13)               SCRATCH AREA FOR SVC 34
         XC    0(20,1),0(1)            ZERO COMMAND BUFFER
         MVC   0(4,1),=AL2(18,0)       LENGTH=18, FLAGS=0
         MVC   4(14,1),10(9)           COPY 14-BYTE COMMAND TEXT
         SR    0,0                     UCMID = 0 (MASTER CONSOLE)
         SVC   34                      ISSUE OPERATOR COMMAND
         BR    11                      RETURN TO RULE HANDLER
*
EXIT     DS    0H
         LM    14,12,12(13)            RESTORE CALLER REGISTERS
         BR    14                      RETURN TO MVS WTO PROCESSOR
*
*-------------------------------------------------------------------*
* STATIC CONSTANTS AND RULE TABLE                                   *
*-------------------------------------------------------------------*
POSTL    POST  0,ASCB=0,ERRET=POSTERR,MF=L
POSTLLEN EQU   *-POSTL
*
* RULE FORMAT (24 BYTES EACH):
*   +00 (1B): FLAGS (80=SUPPRESS, 40=CMD, 20=NOQUEUE, FF=END)
*   +01 (1B): PREFIX LENGTH (1..8)
*   +02 (8B): MESSAGE ID PREFIX
*   +10 (14B): OPERATOR COMMAND / WTOR REPLY TEXT
RULETBL  DS    0F
         DC    X'40',AL1(7),CL8'IST020I ',CL14'S TSO         '
         DC    X'40',AL1(7),CL8'IKT010D ',CL14'R 00,U        '
         DC    X'FF',AL1(0),CL8'        ',CL14'              '
         LTORG
         END   IEECVXIT
><
//*********************************************************************
//ADD2    EXEC PGM=IEBUPDTE,PARM=NEW
//SYSPRINT DD  SYSOUT=*
//SYSUT2   DD  DISP=SHR,DSN=SYS1.UMODCNTL
//SYSIN    DD  DATA,DLM='><'
./ ADD NAME=ZDW0001
//ZDW0001 JOB  (SMP),
//             'INSTALL ZDW0001',
//             CLASS=A,
//             MSGCLASS=A,
//             MSGLEVEL=0,  // (1,1),
//             REGION=4096K
//*********************************************************************
//*
//* Name: SYS1.UMODCNTL(ZDW0001)
//*
//* Desc: INSTALL USERMOD ZDW0001
//*       Add IEECVXIT module for WTOMON
//*
//*********************************************************************
//*
//SMPASM  EXEC SMPASM,M=IEECVXIT
//ASM.SYSLIB DD
//         DD
//         DD
//         DD
//         DD
//         DD
//         DD  DSN=SYS2.MACLIB,DISP=SHR
//RECAPP  EXEC SMPAPP,COND=(0,NE)
//SMPPTFIN DD  *
++USERMOD(ZDW0001).
++VER(Z038) FMID(EBB1102).
++MOD(IEECVXIT) TXLIB(UMODOBJ).
//SMPCNTL  DD  *
 REJECT SELECT(ZDW0001).
 RESETRC.
 RECEIVE SELECT(ZDW0001).
 APPLY SELECT(ZDW0001).
><
//SUBMIT  EXEC PGM=IEBGENER,COND=(0,NE)
//SYSPRINT DD  DUMMY
//SYSIN    DD  DUMMY
//SYSUT1   DD  DISP=SHR,DSN=SYS1.UMODCNTL(ZDW0001)
//SYSUT2   DD  SYSOUT=(A,INTRDR)
