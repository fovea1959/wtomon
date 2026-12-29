//MVSMON  JOB  (SMP),
//             'WTOMON IEECVXIT',
//             CLASS=A,
//             MSGCLASS=X,
//             MSGLEVEL=(1,1),
//             REGION=4096K
//*********************************************************************
//ADD1    EXEC PGM=IEBUPDTE,PARM=NEW
//SYSPRINT DD  SYSOUT=*
//SYSUT2   DD  DISP=SHR,DSN=SYS1.UMODSRC
//SYSIN    DD  DATA,DLM='><'
./ ADD NAME=IEECVXIT
         TITLE 'IEECVXIT - MVS 3.8J WTO FILTER AND CSA FORWARDER'
IEECVXIT CSECT
         USING *,15
         B     ENTRY
         DC    AL1(8),CL8'IEECVXIT'
         DC    C'WTOMONWTOMONWTMONWTOMON'
ENTRY    DS    0H
         STM   14,12,12(13)            SAVE CALLER REGISTERS
         LR    12,15                   ESTABLISH BASE REGISTER
         DROP  15
         USING IEECVXIT,12
*
         LR    11,1                    SAVE IEZVX100 PLIST POINTER
         L     10,0(,11)               R10 -> MSG AREA (LL,MCS,TEXT)
         L     9,4(,11)                R9  -> DESC(2B) + ROUTCDE(2B)
         L     8,8(,11)                R8  -> REQUEST FLAGS (1B)
*
         LH    7,0(,10)                TOTAL LENGTH INCLUDING 4B HDR
         SH    7,=H'4'                 SUBTRACT 4-BYTE HEADER
         BNP   EXIT                    IGNORE EMPTY MESSAGES
         CH    7,=H'126'               CAP AT MAX SLOT SIZE
         BNH   LENOK
         LH    7,=H'126'
LENOK    DS    0H
         LA    6,4(,10)                R6 -> ACTUAL MESSAGE TEXT
*
*---------------------------------------------------------------------*
* STEP 1: SCAN STATIC RULE TABLE (SUPPRESS OR ALTER DESC/ROUTCDE)     *
*---------------------------------------------------------------------*
         LA    2,RULES                 R2 -> FIRST STATIC RULE
RULELOOP DS    0H
         CLI   0(2),X'FF'              END OF TABLE?
         BE    ENQUEUE                 YES, PROCEED TO CSA QUEUE
         SR    3,3
         IC    3,0(,2)                 PREFIX LENGTH
         CR    7,3                     IS WTO SHORTER THAN PREFIX?
         BL    NEXTRULE                YES, CANNOT MATCH
         BCTR  3,0                     DECREMENT FOR EX CLC
         EX    3,CHKPFIX               COMPARE MESSAGE PREFIX
         BE    MATCHED                 FOUND A MATCHING RULE
NEXTRULE DS    0H
         LA    2,16(,2)                ADVANCE TO NEXT 16-BYTE ENTRY
         B     RULELOOP
*
CHKPFIX  CLC   0(0,6),1(2)             EXECUTED PREFIX COMPARE
*
MATCHED  DS    0H
         TM    11(2),X'80'             SUPPRESS FLAG SET IN RULE?
         BZ    CHKMOD                  NO, CHECK CODE MODIFICATION
         OI    0(8),X'40'              TELL COMMTASK: DELETE MESSAGE
         B     EXIT                    DO NOT FORWARD SUPPRESSED MSG
*
CHKMOD   DS    0H
         TM    11(2),X'40'             MODIFY DESC/ROUTCDE FLAG?
         BZ    ENQUEUE                 NO, LEAVE CODES UNCHANGED
         MVC   0(4,9),12(2)            OVERWRITE DESC(2B) & ROUTCDE(2B)
         OI    0(8),X'80'              TELL COMMTASK: CODES CHANGED
*
*---------------------------------------------------------------------*
* STEP 2: COPY WTO INTO CSA RING BUFFER IF STARTED TASK IS ACTIVE     *
*---------------------------------------------------------------------*
ENQUEUE  DS    0H
         L     2,16                    R2 -> CVT (PSA+X'10')
         L     5,204(,2)               R5 -> CVTUSER (CVT+X'CC')
         LTR   5,5                     IS CSA QUEUE ALLOCATED?
         BZ    EXIT                    NO, STC NOT RUNNING
         CLC   0(4,5),=CL4'WTOQ'       VERIFY EYECATCHER
         BNE   EXIT                    INVALID POINTER, ABORT
*
* ATOMICALLY CLAIM NEXT SLOT USING COMPARE-AND-SWAP (CS)
         L     2,12(,5)                LOAD CURRENT WRITE_IDX
CASLOOP  DS    0H
         LR    3,2
         LA    3,1(,3)                 NEXT = WRITE_IDX + 1
         N     3,=F'63'                WRAP MODULO 64
         C     3,16(,5)                WOULD NEXT COLLIDE WITH READ?
         BE    FULLDROP                YES, RING BUFFER IS FULL
         CS    2,3,12(5)               TRY UPDATE WRITE_IDX
         BNE   CASLOOP                 RETRY IF ANOTHER CPU UPDATED
*
* COMPUTE SLOT ADDRESS: WTOQ + 28 + (CLAIMED_IDX * 136)
         MH    2,=H'136'               OFFSET IN SLOTS ARRAY
         LA    4,28(2,5)               R4 -> TARGET STRUCT WTO_SLOT
*
         STH   7,2(,4)                 STORE TEXT_LEN
         MVC   4(4,4),0(9)             COPY DESC_CODES + ROUTE_CODES
         MVI   8(4),C' '               BLANK-PAD TEXT BUFFER
         MVC   9(125,4),8(4)
         BCTR  7,0                     DECREMENT LENGTH FOR EX MVC
         EX    7,COPYTEXT              COPY EBCDIC TEXT INTO SLOT
*
* STORE ISSUER 2-BYTE ASID AT SLOT+134 (0 IF NO ASCB)
         XC    134(2,4),134(4)         DEFAULT ASID = 0
         L     2,548                   R2 -> PSAAOLD (CURRENT ASCB)
         LTR   2,2
         BZ    SETREADY
         MVC   134(2,4),36(2)          COPY ASCBASID (ASCB+X'24')
*
SETREADY DS    0H
         MVC   0(2,4),=H'1'            MARK SLOT READY (SEQ = 1)
*
* WAKE UP STARTED TASK VIA REENTRANT CROSS-MEMORY POST (MF=E)
         LA    1,20(,13)               USE CALLER SAVE AREA WORDS
         MVC   0(POSTLLEN,1),POSTL     COPY MF=L TEMPLATE TO DYNAMIC
         L     2,8(,5)                 STC WORK ECB ADDRESS
         L     3,4(,5)                 STC ASCB ADDRESS
         POST  (2),0,ASCB=(3),ERRET=EXIT,MF=(E,(1))
         B     EXIT
*
COPYTEXT MVC   8(0,4),0(6)             EXECUTED TEXT COPY
*
FULLDROP DS    0H
         L     2,20(,5)                INCREMENT DROPPED COUNTER
DROPLOOP DS    0H
         LR    3,2
         LA    3,1(,3)
         CS    2,3,20(5)
         BNE   DROPLOOP
*
EXIT     DS    0H
         LM    14,12,12(13)            RESTORE REGISTERS
         BR    14                      RETURN TO COMMTASK
*
*---------------------------------------------------------------------*
* READ-ONLY TEMPLATE FOR CROSS-MEMORY POST                            *
*---------------------------------------------------------------------*
POSTL    POST  0,ASCB=0,ERRET=EXIT,MF=L
POSTLLEN EQU   *-POSTL
*
*---------------------------------------------------------------------*
* STATIC RULE TABLE (16 BYTES PER ENTRY)                              *
*   +0  (1B): PREFIX LENGTH (X'FF' = END OF TABLE)                    *
*   +1 (10B): MESSAGE ID PREFIX (PADDED WITH BLANKS)                  *
*   +11 (1B): ACTION (X'80'=SUPPRESS, X'40'=REPLACE DESC/ROUTCDE)     *
*   +12 (2B): NEW DESCRIPTOR CODES (IF X'40')                         *
*   +14 (2B): NEW ROUTING CODES (IF X'40')                            *
*---------------------------------------------------------------------*
RULES    DS    0H
         DC    AL1(7),CL10'IEF403I',X'80',XL4'00000000'
         DC    AL1(7),CL10'IEF404I',X'40',X'0400',X'4000'
         DC    X'FF'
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
//             MSGLEVEL=(1,1),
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
 RESTORE SELECT(ZUM0003).
 RESETRC.
 REJECT SELECT(ZUM0003).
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
