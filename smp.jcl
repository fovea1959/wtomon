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
IEECVXIT TITLE 'MVS 3.8J WTO EXIT - FILTER, AUTO-CMD, AND CSA QUEUE'
*===================================================================*
* MODULE:  IEECVXIT (LPA RESIDENT, REENTRANT, KEY 0 SUPERVISOR)     *
* PURPOSE: 1. SUPPRESS OR ALTER ROUTING/DESC CODES VIA RULE TABLE   *
*          2. ISSUE AUTOMATIC OPERATOR COMMANDS / REPLIES (SVC 34)  *
*          3. ENQUEUE SURVIVING WTOS INTO 64-SLOT CSA RING BUFFER   *
*             (140B SLOTS, 8988B TOTAL CSA) & CROSS-MEMORY POST STC *
*                                                                   *
* CSA HEADER LAYOUT (8988 BYTES IN SP=241, ANCHORED AT CVTUSER):    *
*   +00 (4B): EYECATCHER 'WTOQ'                                     *
*   +04 (4B): STC_ASCB (0 = INACTIVE)                               *
*   +08 (4B): STC_ECB  (CROSS-MEMORY POST ECB IN CSA)               *
*   +12 (4B): WRITE_IDX (PRODUCER INDEX, 0..63)                     *
*   +16 (4B): READ_IDX  (CONSUMER INDEX, 0..63)                     *
*   +20 (4B): DROP_CNT                                              *
*   +24 (2B): STC_ASID                                              *
*   +26 (2B): RESERVED                                              *
*   +28 (8960B): 64 * 140-BYTE RING BUFFER SLOTS                    *
*                                                                   *
* SLOT LAYOUT (140 BYTES):                                          *
*   +00 (4B): SEQ (MESSAGE LENGTH / READY FLAG)                     *
*   +04 (4B): FLAGS (WQE ROUTING/DESC FLAGS)                        *
*   +08 (2B): ASID (ISSUER ASID FROM PSAAOLD+X'24')                 *
*   +10 (2B): RESERVED                                              *
*   +12 (128B): TEXT (SPACE-PADDED MESSAGE TEXT)                    *
*===================================================================*
IEECVXIT CSECT
         STM   14,12,12(13)            SAVE CALLER REGISTERS
         BALR  12,0                    ESTABLISH ADDRESSABILITY
         USING *,12
*
* SINGLE DEREFERENCE OF R1 PARM LIST TO GET WQE ADDRESS
         LTR   1,1                     VALID PARM LIST?
         BZ    EXIT                    NO, EXIT SAFELY
         L     6,0(,1)                 R6 -> WQE
         LTR   6,6                     VALID WQE POINTER?
         BZ    EXIT                    NO, EXIT SAFELY
*
* EXTRACT WQE TEXT LENGTH AND POINTER (WQE+26 = LEN, WQE+28 = TEXT)
         LH    7,26(,6)                R7 = WQE TEXT LENGTH
         LTR   7,7                     ZERO OR NEGATIVE LENGTH?
         BNP   ENQUEUE                 SKIP RULE SCAN, ENQUEUE ONLY
         CH    7,=H'128'               CAP AT 128 BYTES
         BNH   LENOK
         LA    7,128
LENOK    DS    0H
         LA    8,28(,6)                R8 -> WQE MESSAGE TEXT
*
*-------------------------------------------------------------------*
* STEP 1: SCAN STATIC RULE TABLE FOR SUPPRESS / ROUTE / AUTO-CMD    *
*-------------------------------------------------------------------*
         LA    9,RULETAB               R9 -> START OF RULE TABLE
RULELOOP DS    0H
         CLI   0(9),X'FF'              END OF TABLE?
         BE    ENQUEUE                 YES, NO MATCH -> ENQUEUE
         IC    10,1(,9)                R10 = PREFIX LENGTH
         LTR   10,10                   GUARD ZERO-LENGTH RULE
         BNP   NEXTRULE
         CR    7,10                    IS WQE TEXT >= PREFIX LEN?
         BL    NEXTRULE                NO, CANNOT MATCH
         LR    11,10
         BCTR  11,0                    LENGTH - 1 FOR EX CLC
         EX    11,CMPRULE              COMPARE PREFIX WITH WQE TEXT
         BE    HITRULE                 MATCHED RULE!
*
NEXTRULE DS    0H
         LA    9,32(,9)                ADVANCE TO NEXT 32-BYTE ENTRY
         B     RULELOOP
*
CMPRULE  CLC   2(0,9),0(8)             EXECUTED PREFIX COMPARE
*
*-------------------------------------------------------------------*
* STEP 2: APPLY MATCHED RULE ACTION                                 *
*-------------------------------------------------------------------*
HITRULE  DS    0H
         TM    0(9),X'80'              SUPPRESS MESSAGE?
         BZ    CHKRTE
         OI    16(6),X'80'             SET WQE SUPPRESS FLAG (WQEMCSF1)
         B     CHKCMD                  CHECK FOR AUTO-CMD BEFORE EXIT
*
CHKRTE   DS    0H
         TM    0(9),X'40'              OVERRIDE ROUTING/DESC CODES?
         BZ    CHKCMD
         MVC   18(2,6),16(9)           COPY NEW ROUTING CODES
         MVC   20(2,6),18(9)           COPY NEW DESCRIPTOR CODES
*
CHKCMD   DS    0H
         TM    0(9),X'20'              ISSUE AUTOMATIC SVC 34 COMMAND?
         BZ    CHKQUEUE
         LA    1,20(,9)                R1 -> SVC 34 PARM LIST IN RULE
         SR    0,0                     R0 = 0 (MASTER CONSOLE)
         SVC   34                      ISSUE OPERATOR COMMAND
*
CHKQUEUE DS    0H
         TM    0(9),X'80'              WAS MESSAGE SUPPRESSED?
         BO    EXIT                    YES, DO NOT QUEUE TO WTOMON
*
*-------------------------------------------------------------------*
* STEP 3: COPY WTO INTO CSA RING BUFFER IF STARTED TASK IS ACTIVE   *
*-------------------------------------------------------------------*
ENQUEUE  DS    0H
         L     2,16                    R2 -> CVT (PSA+X'10')
         L     5,204(,2)               R5 -> CVTUSER (CVT+X'CC')
         LTR   5,5                     IS CSA QUEUE ALLOCATED?
         BZ    EXIT                    NO, STC NOT RUNNING
         CLC   0(4,5),=CL4'WTOQ'       VERIFY EYECATCHER
         BNE   EXIT                    INVALID POINTER, ABORT
         L     3,4(,5)                 R3 = STC_ASCB
         LTR   3,3                     IS WTOMON ACTIVE?
         BZ    EXIT                    NO, SKIP ENQUEUE & POST
*
* RESERVE NEXT WRITE SLOT VIA COMPARE-AND-SWAP (CS)
CASLOOP  DS    0H
         L     2,12(,5)                R2 = CURRENT WRITE_IDX
         LA    3,1(,2)                 R3 = WRITE_IDX + 1
         N     3,=F'63'                WRAP MODULO 64
         C     3,16(,5)                WOULD OVERRUN READ_IDX?
         BE    FULLDROP                YES, RING BUFFER FULL
         CS    2,3,12(5)               ATOMICALLY CLAIM SLOT R2
         BNE   CASLOOP                 RETRY IF ANOTHER TASK WON
*
* COMPUTE SLOT ADDRESS: CSA + 28 + (R2 * 140)
         LR    8,2                     R8 = CLAIMED SLOT INDEX (0..63)
         MH    8,=H'140'               140 BYTES PER SLOT
         LA    8,28(8,5)               R8 -> TARGET SLOT IN CSA
*
* POPULATE SLOT (+00 SEQ, +04 FLAGS, +08 ASID, +12 TEXT)
         MVC   12(128,8),=CL128' '     PAD TEXT AREA WITH SPACES
         MVC   4(4,8),16(6)            COPY WQE FLAGS (WQE+16)
         L     2,548                   R2 -> PSAAOLD (ISSUER ASCB)
         LTR   2,2
         BZ    ZEROASID
         MVC   8(2,8),36(2)            COPY ISSUER ASID (ASCB+X'24')
         B     CHKTXTLN
ZEROASID DS    0H
         XC    8(2,8),8(8)             CLEAR ASID IF NO ASCB
*
CHKTXTLN DS    0H
         LTR   7,7                     ANY TEXT BYTES TO COPY?
         BNP   SETSEQ
         LR    11,7
         BCTR  11,0                    LENGTH - 1 FOR EX MVC
         EX    11,CPYTEXT              COPY WQE TEXT TO SLOT+12
*
SETSEQ   DS    0H
         ST    7,0(,8)                 STORE LENGTH/SEQ LAST (READY)
*
* WAKE UP STARTED TASK VIA REENTRANT CROSS-MEMORY POST (MF=E)
POSTSTC  DS    0H
         L     3,4(,5)                 RELOAD STC_ASCB
         LTR   3,3                     STILL ACTIVE?
         BZ    EXIT                    NO, SKIP POST
         LA    1,20(,13)               SCRATCH AREA IN CALLER SAVE AREA
         MVC   0(POSTLLEN,1),POSTL     COPY MF=L TEMPLATE TO DYNAMIC
         LA    2,8(,5)                 R2 -> CSA WORK ECB (CSA+8)
         POST  (2),0,ASCB=(3),ERRET=POSTERR,MF=(E,(1))
         B     EXIT
*
FULLDROP DS    0H
         L     2,20(,5)                INCREMENT DROP_CNT
         LA    3,1(,2)
         CS    2,3,20(5)
         BNE   FULLDROP
*
EXIT     DS    0H
         LM    14,12,12(13)            RESTORE CALLER REGISTERS
         BR    14                      RETURN TO IEAVVWTO
*
* STANDALONE CROSS-MEMORY POST ERROR EXIT (NO BASE REG REQUIRED)
POSTERR  DS    0H
         BR    14                      RETURN TO MVS POST SUPERVISOR
*
CPYTEXT  MVC   12(0,8),28(6)           EXECUTED COPY TO SLOT+12
*
*-------------------------------------------------------------------*
* STATIC REENTRANT CROSS-MEMORY POST TEMPLATE (MF=L)                *
*-------------------------------------------------------------------*
POSTL    POST  0,ASCB=0,ERRET=POSTERR,MF=L
POSTLLEN EQU   *-POSTL
*
*-------------------------------------------------------------------*
* STATIC RULE TABLE (32 BYTES PER ENTRY, TERMINATED BY X'FF')       *
*   +00 (1B): ACTION FLAGS (X'80'=SUPPRESS, X'40'=ROUTE, X'20'=CMD) *
*   +01 (1B): PREFIX LENGTH (1..14)                                 *
*   +02 (14B): MESSAGE ID PREFIX                                    *
*   +16 (2B): NEW ROUTCDE (IF X'40')                                *
*   +18 (2B): NEW DESC CODE (IF X'40')                              *
*   +20 (12B): SVC 34 PARM LIST (AL2(LEN,0),C'CMD...') (IF X'20')   *
*-------------------------------------------------------------------*
RULETAB  DS    0F
* EXAMPLE: AUTO-START TSO WHEN VTAM INITIALIZES (IST020I)
         DC    X'20',AL1(7),CL14'IST020I'
         DC    AL2(0,0)
         DC    AL2(9,0),CL8'S TSO   '
* END OF TABLE MARKER
         DC    X'FF',31X'00'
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
