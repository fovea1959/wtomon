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
IEECVXIT TITLE 'MVS 3.8J WTO USER EXIT - R1 -> A(EXITPARM)'
*===================================================================*
* MODULE:  IEECVXIT (LPA WTO INSTALLATION EXIT FOR MVS 3.8J)        *
*                                                                   *
* EXACT PARAMETER LIST PROVED BY V23 HEX DUMP:                      *
*   - IN V23, WE DID 'LR 6,1' (TREATING R1 AS EXITPARM ITSELF),     *
*     AND OFFSET +00 OF THE DUMP WAS '009D0D24'!                    *
*   - '009D0D24' IS A 24-BIT POINTER IN SQA/LSQA (0x009D0D24) —     *
*     WHICH IS A(EXITPARM)!!                                        *
*   - R1 POINTS TO A 1-WORD PARAMETER LIST:                         *
*       0(,1) -> A(EXITPARM)  (136-BYTE STRUCTURE AT 009D0D24!)     *
*   - THAT'S WHY V23 SAW '009D0D24' AT +00000 AND '009D0C8A' AT     *
*     +00024 (R1 WAS THE CALLER'S REGISTER/PARMLIST AREA)!          *
*   - DEREFERENCING 'L 6,0(,1)' LOADS 009D0D24 INTO R6, WHICH       *
*     POINTS DIRECTLY TO EXITPARM:                                  *
*       +00 (128B): CHAR TEXT[128]  (SPACE-PADDED MESSAGE TEXT)     *
*       +80 (2B):   UNSIGNED SHORT ROUT (0 = SUPPRESS WTO)          *
*       +82 (2B):   UNSIGNED SHORT RSV1                             *
*       +84 (2B):   UNSIGNED SHORT DESC                             *
*       +86 (2B):   UNSIGNED SHORT RSV2                             *
*===================================================================*
IEECVXIT CSECT
         STM   14,12,12(13)            SAVE CALLER REGISTERS
         BALR  12,0                    ESTABLISH BASE REGISTER
         USING *,12
*
         LTR   1,1                     VALID OS PARMLIST POINTER?
         BZ    EXIT                    NO, RETURN IMMEDIATELY
         L     6,0(,1)                 R6 -> 136-BYTE EXITPARM
         LTR   6,6                     VALID EXITPARM POINTER?
         BZ    EXIT                    NO, RETURN IMMEDIATELY
*
*-------------------------------------------------------------------*
* STEP 1: COMPUTE TRIMMED MESSAGE LENGTH (1..128) FROM TEXT[128]    *
*-------------------------------------------------------------------*
         LA    10,128                  START AT END OF 128-BYTE TEXT
         LA    15,127(,6)              R15 -> LAST BYTE TEXT[127]
TRIMLP   DS    0H
         CLI   0(15),C' '              TRAILING SPACE?
         BNE   CHKZERO                 NO, CHECK FOR NUL
         BCTR  15,0
         BCT   10,TRIMLP
         B     EXIT                    ALL SPACES -> NOTHING TO QUEUE
CHKZERO  DS    0H
         CLI   0(15),X'00'             TRAILING NUL?
         BNE   LENOK
         BCTR  15,0
         BCT   10,TRIMLP
         B     EXIT
LENOK    DS    0H
*
*-------------------------------------------------------------------*
* STEP 2: STATIC RULE TABLE (SUPPRESS OR ALTER ROUT / DESC CODES)   *
*   IN EXITPARM:                                                    *
*     +128 (X'80'): ROUT (SET TO 0 TO SUPPRESS WTO)                 *
*     +132 (X'84'): DESC                                            *
*-------------------------------------------------------------------*
         LA    9,RULES                 R9 -> FIRST RULE ENTRY
RULELOOP DS    0H
         CLI   0(9),X'FF'              END OF RULE TABLE?
         BE    ENQUEUE                 YES, NO RULE MATCHED
         SR    14,14
         IC    14,1(,9)                R14 = PREFIX LENGTH
         LTR   14,14                   VALID PREFIX LENGTH?
         BNP   NEXTRULE
         CR    10,14                   MESSAGE AT LEAST PREFIX LEN?
         BL    NEXTRULE                NO, SKIP RULE
         BCTR  14,0                    LENGTH - 1 FOR EX CLC
         EX    14,CHKPFIX              COMPARE TEXT[0..] AGAINST PREFIX
         BNE   NEXTRULE
*
* RULE MATCHED - APPLY ACTION FLAGS
         TM    0(9),X'80'              SUPPRESS MESSAGE?
         BZ    CHKROUT
         XC    128(2,6),128(6)         EXITPARM.ROUT = 0 (SUPPRESS)
         B     EXIT                    DO NOT ENQUEUE SUPPRESSED WTO
CHKROUT  DS    0H
         TM    0(9),X'40'              OVERRIDE ROUTING/DESC CODES?
         BZ    ENQUEUE
         MVC   128(2,6),2(9)           EXITPARM.ROUT = NEW ROUT
         MVC   132(2,6),4(9)           EXITPARM.DESC = NEW DESC
         B     ENQUEUE
*
CHKPFIX  CLC   0(0,6),6(9)             EXECUTED PREFIX COMPARE
*
NEXTRULE DS    0H
         LA    9,22(,9)                ADVANCE TO NEXT 22-BYTE RULE
         B     RULELOOP
*
*-------------------------------------------------------------------*
* STEP 3: ENQUEUE SURVIVING WTO INTO CSA RING BUFFER (CVTUSER)      *
*-------------------------------------------------------------------*
ENQUEUE  DS    0H
         L     2,16                    R2 -> CVT (PSA+X'10')
         L     5,204(,2)               R5 -> CVTUSER (CVT+X'CC')
         LTR   5,5                     IS CSA QUEUE ALLOCATED?
         BZ    EXIT                    NO, STC NOT RUNNING
         CLC   0(4,5),=CL4'WTOQ'       VERIFY EYECATCHER
         BNE   EXIT                    INVALID POINTER, ABORT
         L     3,4(,5)                 R3 -> STC_ASCB
         LTR   3,3                     IS WTOMON ACTIVE?
         BZ    EXIT                    NO, SKIP ENQUEUE
*
* ATOMICALLY CLAIM NEXT RING BUFFER SLOT VIA COMPARE-AND-SWAP (CS)
CLAIMLP  DS    0H
         L     7,12(,5)                R7 = CURRENT WRITE_IDX
         LA    8,1(,7)                 R8 = WRITE_IDX + 1
         N     8,=F'63'                WRAP MODULO 64
         C     8,16(,5)                WOULD OVERRUN READ_IDX?
         BE    RINGFULL                YES, INCREMENT DROPPED COUNT
         CS    7,8,12(5)               ATOMICALLY UPDATE WRITE_IDX
         BNE   CLAIMLP                 CONTENTION, RETRY
*
* COMPUTE SLOT ADDRESS: CSA + 28 + (CLAIMED_IDX * 140)
         LR    8,7                     R8 = CLAIMED WRITE_IDX (0..63)
         MH    8,=H'140'               140 BYTES PER SLOT
         LA    8,28(8,5)               R8 -> TARGET SLOT IN CSA
*
* POPULATE 140-BYTE SLOT FROM 136-BYTE EXITPARM (R6)
         MVC   4(2,8),128(6)           COPY EXITPARM.ROUT (+80)
         MVC   6(2,8),132(6)           COPY EXITPARM.DESC (+84)
         L     2,548                   PSAAOLD (ISSUER ASCB)
         MVC   8(2,8),36(2)            SAVE ISSUER ASID (ASCB+X'24')
         XC    10(2,8),10(8)           ZERO RESERVED HALFWORD
         MVC   12(128,8),0(6)          COPY FULL 128B EXITPARM.TEXT
         ST    10,0(,8)                STORE TRIMMED LEN IN SEQ LAST
*
* WAKE UP STARTED TASK VIA REENTRANT CROSS-MEMORY POST (MF=E)
         LA    1,20(,13)               SCRATCH AREA IN CALLER SAVE AREA
         MVC   0(POSTLLEN,1),POSTL     COPY MF=L TEMPLATE TO DYNAMIC
         LA    2,8(,5)                 CSA WORK ECB ADDRESS (CSA+8)
         L     3,4(,5)                 STC ASCB ADDRESS
         POST  (2),0,ASCB=(3),ERRET=POSTERR,MF=(E,(1))
         B     EXIT
*
RINGFULL DS    0H
         L     7,20(,5)                CURRENT DROPPED COUNT
         LA    8,1(,7)
         CS    7,8,20(5)               ATOMICALLY INCREMENT DROPPED
         BNE   RINGFULL
*
EXIT     DS    0H
         LM    14,12,12(13)            RESTORE CALLER REGISTERS
         BR    14                      RETURN TO IEAVVWTO
*
POSTERR  DS    0H
         BR    14                      RETURN TO MVS POST SUPERVISOR
*
*-------------------------------------------------------------------*
* STATIC CONSTANTS AND RULE TABLE                                   *
*-------------------------------------------------------------------*
POSTL    POST  0,ASCB=0,ERRET=POSTERR,MF=L
POSTLLEN EQU   *-POSTL
*
* RULE FORMAT (22 BYTES EACH):
*   +00 (1B): ACTION (X'80'=SUPPRESS, X'40'=RE-ROUTE)
*   +01 (1B): PREFIX LENGTH (1..16)
*   +02 (2B): NEW ROUTING CODES
*   +04 (2B): NEW DESCRIPTOR CODES
*   +06 (16B): MESSAGE ID PREFIX
RULES    DS    0F
         DC    X'80',AL1(7),XL2'0000',XL2'0000',CL16'IEF236I'
         DC    X'FF'                   END OF TABLE MARKER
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
//             MSGCLASS=F,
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
 RESTORE SELECT(ZDW0001).
 RESETRC.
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
