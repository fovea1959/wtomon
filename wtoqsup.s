WTOQSUP  TITLE 'MVS 3.8J CSA WTO QUEUE HELPERS - DSECT (WTOQSUP-V19)'
*===================================================================*
* FILE:    WTOQSUP-V19.S                                            *
* MODULE:  WTOQSUP (CC370 ASSEMBLER HELPERS FOR WTOMON)               *
*===================================================================*
*
NUMSLOTS EQU   64                      NUMBER OF RING BUFFER SLOTS
SLOTMASK EQU   NUMSLOTS-1              POWER-OF-TWO WRAP MASK (63)
SLOTSIZE EQU   140                     BYTES PER RING BUFFER SLOT
*
WTOQHDR  DSECT
WQHEYE   DS    CL4                     +00: EYECATCHER 'WTOQ'
WQHASCB  DS    A                       +04: STC_ASCB ADDRESS
WQHECB   DS    F                       +08: CROSS-MEMORY POST ECB
WQHWRIDX DS    F                       +0C: WRITE_IDX (0..NUMSLOTS-1)
WQHRDIDX DS    F                       +10: READ_IDX  (0..NUMSLOTS-1)
WQHDROP  DS    F                       +14: DROPPED WTO COUNTER
WQHASID  DS    H                       +18: STC_ASID
WQHRSV   DS    H                       +1A: RESERVED PADDING
WQHSLTA  DS    0F                      +1C: START OF SLOT ARRAY
HDRSIZE  EQU   WQHSLTA-WTOQHDR         CSA HEADER SIZE (28 BYTES)
CSASIZE  EQU   HDRSIZE+(NUMSLOTS*SLOTSIZE) TOTAL CSA SIZE (8988 BYTES)
*
WTOSLOT  DSECT
WSLSEQ   DS    F                       +00: MESSAGE LEN (0 = FREE)
WSLROUT  DS    H                       +04: ROUTING CODES
WSLDESC  DS    H                       +06: DESCRIPTOR CODES
WSLASID  DS    H                       +08: ISSUER ASID
WSLRSV   DS    H                       +0A: RESERVED PADDING
WSLTEXT  DS    CL128                   +0C: 128-BYTE EBCDIC TEXT
*
WTOQSUP  CSECT
         ENTRY WTOQINIT
         ENTRY WTOQMSG
         ENTRY WTOQWAIT
         ENTRY WTOQACK
         ENTRY QTOQACK
         ENTRY WTOQTERM
*
WTOQINIT DS    0H
         STM   14,12,12(13)
         BALR  12,0
         USING *,12
         ST    13,SAVEINIT+4
         LA    13,SAVEINIT
*
         MODESET KEY=ZERO,MODE=SUP
*
         L     2,16                    R2 -> CVT (PSA+X'10')
         L     5,204(,2)               R5 -> CVTUSER (CVT+X'CC')
         USING WTOQHDR,5
         LTR   5,5
         BZ    ALLOCNEW
         CLC   WQHEYE(4),=CL4'WTOQ'    ALREADY ALLOCATED?
         BE    REUSECSA
*
ALLOCNEW DS    0H
         GETMAIN RU,LV=CSASIZE,SP=241
         LR    5,1                     R5 -> NEW CSA BLOCK
         LR    2,5
         L     3,=A(CSASIZE)
         SR    4,4
         SR    15,15
         MVCL  2,14                    ZERO ENTIRE CSA BLOCK
*
         MVC   WQHEYE(4),=CL4'WTOQ'    SET EYECATCHER
         L     2,16
         ST    5,204(,2)               ANCHOR IN CVTUSER
         B     ACTIVATE
*
REUSECSA DS    0H
         XC    WQHASCB(4),WQHASCB      PAUSE IEECVXIT POSTS
         XC    WQHECB(4),WQHECB        CLEAR CSA WORK ECB
         L     2,WQHWRIDX              SYNC READ_IDX = WRITE_IDX
         ST    2,WQHRDIDX
*
ACTIVATE DS    0H
         ST    5,CSAPTR
         L     2,548                   PSAAOLD (OUR ASCB)
         LH    3,36(,2)                LOAD 2-BYTE ASID (ASCB+X'24')
         STH   3,WQHASID               SAVE STC_ASID IN CSA HEADER
         XC    WQHECB(4),WQHECB        CLEAR CSA WORK ECB
         ST    2,WQHASCB               STORE STC_ASCB LAST
*
         XC    COMMADDR(4),COMMADDR
         EXTRACT COMMADDR,FIELDS=COMM
         L     2,COMMADDR
         LTR   2,2
         BZ    NOCOMM
         L     3,0(,2)                 R3 -> CONSOLE ECB
         LTR   3,3
         BZ    NOCOMM
         ST    3,ECBLIST               ECBLIST[0] = CONSOLE ECB
         LA    3,WQHECB                ECBLIST[1] = CSA WORK ECB
         ST    3,ECBLIST+4
         LA    3,TIMERECB              ECBLIST[2] = TIMER ECB
         O     3,=X'80000000'          END-OF-LIST FLAG
         ST    3,ECBLIST+8
         MVI   HASCOMM,X'01'
*
         LA    4,4(,2)                 R4 -> COMCIBPT
         L     3,0(,4)                 R3 -> START CIB (IF ANY)
         LTR   3,3
         BZ    SETLIMIT
         QEDIT ORIGIN=(4),BLOCK=(3)    FREE START CIB
         L     2,COMMADDR
         LA    4,4(,2)
SETLIMIT DS    0H
         QEDIT ORIGIN=(4),CIBCTR=5     ALLOW UP TO 5 QUEUED CIBS
         B     INITDONE
*
NOCOMM   DS    0H
         MVI   HASCOMM,X'00'
         LA    3,WQHECB                ECBLIST[0] = CSA WORK ECB
         ST    3,ECBLIST
         LA    3,TIMERECB              ECBLIST[1] = TIMER ECB
         O     3,=X'80000000'
         ST    3,ECBLIST+4
*
INITDONE DS    0H
         DROP  5
         MODESET KEY=NZERO,MODE=PROB
         L     15,CSAPTR               RETURN CSA POINTER IN R15
         L     13,4(,13)
         L     14,12(,13)
         LM    0,12,20(13)
         BR    14
         DROP  12
*
WTOQMSG  DS    0H
         STM   14,12,12(13)
         BALR  12,0
         USING *,12
         ST    13,SAVEMSG+4
         LA    13,SAVEMSG
*
         LTR   1,1
         BZ    MSGDONE
         L     7,0(,1)                 R7 -> C STRING
         LTR   7,7
         BZ    MSGDONE
*
         SR    8,8                     R8 = LENGTH COUNTER
         LR    9,7
MSGLENLP DS    0H
         CLI   0(9),X'00'
         BE    MSGLENOK
         LA    8,1(,8)
         LA    9,1(,9)
         CH    8,=H'120'
         BL    MSGLENLP
MSGLENOK DS    0H
         LTR   8,8
         BZ    MSGDONE
*
         MVC   WTOTXT(120),=CL120' '
         LR    14,8
         BCTR  14,0
         EX    14,CPYWTO
         LA    8,4(,8)                 INCLUDE 4-BYTE WTO HEADER
         STH   8,WTOLEN
         WTO   MF=(E,WTOBUF)
*
MSGDONE  DS    0H
         L     13,4(,13)
         L     14,12(,13)
         LM    0,12,20(13)
         BR    14
CPYWTO   MVC   WTOTXT(0),0(7)
         DROP  12
*
WTOQWAIT DS    0H
         STM   14,12,12(13)
         BALR  12,0
         USING *,12
         ST    13,SAVEWAIT+4
         LA    13,SAVEWAIT
*
         SR    7,7                     R7 -> CMD_BUF
         SR    8,8                     R8 = MAX_LEN
         L     9,=F'500'               DEFAULT TIMEOUT = 500 CS
         LTR   1,1
         BZ    ARGSOK
         L     7,0(,1)
         L     8,4(,1)
         L     9,8(,1)
         LTR   9,9
         BP    ARGSOK
         L     9,=F'500'
ARGSOK   DS    0H
         ST    9,TMODUR
*
         L     5,CSAPTR
         LTR   5,5
         BZ    RETSTOP
         USING WTOQHDR,5
*
         CLI   HASCOMM,X'01'
         BNE   ARMWORK
         L     2,COMMADDR
         L     3,4(,2)                 COMCIBPT
         LTR   3,3
         BNZ   PROCCIB
*
ARMWORK  DS    0H
         MODESET KEY=ZERO,MODE=SUP
         XC    WQHECB(4),WQHECB
         MODESET KEY=NZERO,MODE=PROB
*
         L     2,WQHWRIDX              WRITE_IDX
         C     2,WQHRDIDX              READ_IDX
         BNE   RETWORK                 WTO ALREADY QUEUED
*
         XC    TIMERECB(4),TIMERECB
         MVI   TMOACTV,X'01'
         STIMER REAL,TIMEXIT,BINTVL=TMODUR
*
         MODESET KEY=ZERO,MODE=SUP
         WAIT  1,ECBLIST=ECBLIST
         MODESET KEY=NZERO,MODE=PROB
*
         CLI   TMOACTV,X'01'
         BNE   CHKWAKUP
         TM    TIMERECB,X'40'
         BO    CHKWAKUP
         TTIMER CANCEL
CHKWAKUP DS    0H
         MVI   TMOACTV,X'00'
*
         CLI   HASCOMM,X'01'
         BNE   CHKWORK
         L     2,COMMADDR
         L     3,4(,2)                 COMCIBPT
         LTR   3,3
         BNZ   PROCCIB
*
CHKWORK  DS    0H
         TM    WQHECB,X'40'
         BO    RETWORK
         L     2,WQHWRIDX
         C     2,WQHRDIDX
         BNE   RETWORK
*
         TM    TIMERECB,X'40'
         BO    RETTMO
         B     ARMWORK
*
PROCCIB  DS    0H
         CLI   4(3),X'40'              STOP (P WTOMON)?
         BE    DOSTOP
         CLI   4(3),X'44'              MODIFY (F WTOMON,...)?
         BNE   FREECIB
*
         LTR   7,7
         BZ    FREECIB
         LTR   8,8
         BNP   FREECIB
         MVI   0(7),X'00'
         SR    10,10
         ICM   10,B'0011',14(3)        CIBDATLN (+0E)
         LTR   10,10
         BNP   FREECIB
         LR    11,8
         BCTR  11,0                    MAX_LEN - 1
         CR    10,11
         BNH   CMDLENOK
         LR    10,11
CMDLENOK DS    0H
         LTR   10,10
         BNP   TERMCMD
         LR    14,10
         BCTR  14,0
         EX    14,CPYCMD
TERMCMD  DS    0H
         LA    14,0(10,7)
         MVI   0(14),X'00'
*
         MODESET KEY=ZERO,MODE=SUP
         L     2,COMMADDR
         LA    4,4(,2)
         QEDIT ORIGIN=(4),BLOCK=(3)
         MODESET KEY=NZERO,MODE=PROB
         LA    15,2                    WTOQ_WAIT_MODIFY
         B     WAITEXIT
*
FREECIB  DS    0H
         MODESET KEY=ZERO,MODE=SUP
         L     2,COMMADDR
         LA    4,4(,2)
         QEDIT ORIGIN=(4),BLOCK=(3)
         MODESET KEY=NZERO,MODE=PROB
         B     ARMWORK
*
DOSTOP   DS    0H
         MODESET KEY=ZERO,MODE=SUP
         L     2,COMMADDR
         LA    4,4(,2)
         QEDIT ORIGIN=(4),BLOCK=(3)
         MODESET KEY=NZERO,MODE=PROB
RETSTOP  DS    0H
         LA    15,3                    WTOQ_WAIT_STOP
         B     WAITEXIT
*
RETWORK  DS    0H
         LA    15,1                    WTOQ_WAIT_WORK
         B     WAITEXIT
*
RETTMO   DS    0H
         LA    15,4                    WTOQ_WAIT_TIMEOUT
*
WAITEXIT DS    0H
         DROP  5
         L     13,4(,13)
         L     14,12(,13)
         LM    0,12,20(13)
         BR    14
CPYCMD   MVC   0(0,7),16(3)
         DROP  12
TIMEXIT  DS    0H
         STM   14,12,12(13)
         BALR  12,0
         USING *,12
         ST    13,SAVETIM+4
         LA    13,SAVETIM
         POST  TIMERECB
         L     13,4(,13)
         L     14,12(,13)
         LM    0,12,20(13)
         BR    14
         DROP  12
*
WTOQACK  DS    0H
QTOQACK  DS    0H
         STM   14,12,12(13)
         BALR  12,0
         USING *,12
         ST    13,SAVEACK+4
         LA    13,SAVEACK
*
         LTR   1,1
         BZ    ACKEXIT
         L     5,0(,1)                 R5 -> Q
         LTR   5,5
         BZ    ACKEXIT
         USING WTOQHDR,5
         L     7,4(,1)                 R7 = IDX
         N     7,=A(SLOTMASK)
         L     8,8(,1)                 R8 = NEXT_IDX
         N     8,=A(SLOTMASK)
*
         LR    9,7
         MH    9,=AL2(SLOTSIZE)
         LA    9,WQHSLTA(9)            R9 -> &Q->SLOTS[IDX]
         USING WTOSLOT,9
*
         MODESET KEY=ZERO,MODE=SUP
         XC    WSLSEQ(4),WSLSEQ        Q->SLOTS[IDX].SEQ = 0
         ST    8,WQHRDIDX              Q->READ_IDX = NEXT_IDX
         MODESET KEY=NZERO,MODE=PROB
         DROP  5,9
*
ACKEXIT  DS    0H
         L     13,4(,13)
         L     14,12(,13)
         LM    0,12,20(13)
         BR    14
         DROP  12
*
WTOQTERM DS    0H
         STM   14,12,12(13)
         BALR  12,0
         USING *,12
         ST    13,SAVETERM+4
         LA    13,SAVETERM
*
         L     5,CSAPTR
         LTR   5,5
         BZ    TERMDONE
         USING WTOQHDR,5
         MODESET KEY=ZERO,MODE=SUP
         XC    WQHASCB(4),WQHASCB      CLEAR STC_ASCB
         XC    WQHECB(4),WQHECB        CLEAR CSA WORK ECB
         MODESET KEY=NZERO,MODE=PROB
         DROP  5
*
TERMDONE DS    0H
         L     13,4(,13)
         L     14,12(,13)
         LM    0,12,20(13)
         BR    14
         DROP  12
*
SAVEINIT DS    18F
SAVEMSG  DS    18F
SAVEWAIT DS    18F
SAVEACK  DS    18F
SAVETERM DS    18F
SAVETIM  DS    18F
CSAPTR   DC    F'0'
COMMADDR DC    F'0'
         DS    0F
ECBLIST  DS    3F
TIMERECB DC    F'0'
TMODUR   DC    F'500'
TMOACTV  DC    X'00'
HASCOMM  DC    X'00'
*
         DS    0F
WTOBUF   DS    0CL124
WTOLEN   DC    H'4'
WTOFLGS  DC    H'0'
WTOTXT   DC    CL120' '
         LTORG
         END   WTOQSUP
