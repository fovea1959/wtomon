IEECVXIT TITLE 'MVS 3.8J WTO USER EXIT - DSECT (IEECVXIT-V28)'
*===================================================================*
* FILE:    IEECVXIT-V28.S                                           *
* MODULE:  IEECVXIT (LPA WTO INSTALLATION EXIT FOR MVS 3.8J)        *
*                                                                   *
* USES WTOQHDR, WTOSLOT, AND EXITPARM DSECTS MAPPING THE EXACT      *
* 28-BYTE HEADER / 8988-BYTE CSA LAYOUT FROM WTOQ.H.                *
* SUPPORTS SUPPRESS (X'80'), REROUTE (X'40'), AND SVC 34 (X'20').   *
*===================================================================*
*
* RING BUFFER GEOMETRY CONSTANTS
NUMSLOTS EQU   64                      NUMBER OF RING BUFFER SLOTS
SLOTMASK EQU   NUMSLOTS-1              POWER-OF-TWO WRAP MASK (63)
SLOTSIZE EQU   140                     BYTES PER RING BUFFER SLOT
*
*-------------------------------------------------------------------*
* CSA RING BUFFER & EXITPARM DSECT DEFINITIONS                      *
*-------------------------------------------------------------------*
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
*
WTOSLOT  DSECT
WSLSEQ   DS    F                       +00: MESSAGE LEN (0 = FREE)
WSLROUT  DS    H                       +04: ROUTING CODES
WSLDESC  DS    H                       +06: DESCRIPTOR CODES
WSLASID  DS    H                       +08: ISSUER ASID
WSLRSV   DS    H                       +0A: RESERVED PADDING
WSLTEXT  DS    CL128                   +0C: 128-BYTE EBCDIC TEXT
*
EXITPARM DSECT
EPXTEXT  DS    CL128                   +00: SPACE-PADDED MESSAGE TEXT
EPXROUT  DS    H                       +80: ROUTING CODES (0=SUPPRESS)
EPXRSV1  DS    H                       +82: RESERVED
EPXDESC  DS    H                       +84: DESCRIPTOR CODES
EPXRSV2  DS    H                       +86: RESERVED
*
RULEENT  DSECT
RLACT    DS    X                       +00: ACTION FLAGS
RLACTSP  EQU   X'80'                   SUPPRESS WTO MESSAGE
RLACTRT  EQU   X'40'                   OVERRIDE ROUT/DESC CODES
RLACTCM  EQU   X'20'                   ISSUE COMMAND VIA SVC 34
RLACTEN  EQU   X'FF'                   END OF RULE TABLE MARKER
RLPLEN   DS    AL1                     +01: PREFIX LENGTH (1..16)
RLROUT   DS    H                       +02: NEW ROUTING CODES
RLDESC   DS    H                       +04: NEW DESCRIPTOR CODES
RLCMDOFF DS    H                       +06: BYTE OFFSET IN CMDTBL
RLPREFIX DS    CL16                    +08: MESSAGE ID PREFIX
RULESIZE EQU   *-RULEENT               RULE ENTRY SIZE (24 BYTES)
*
CMDENT   DSECT
CMDLEN   DS    H                       +00: MGCR LENGTH (4 + TEXT)
CMDFLG   DS    H                       +02: MGCR FLAGS (X'0000')
CMDTEXT  DS    CL32                    +04: COMMAND TEXT
CMDSIZE  EQU   *-CMDENT                COMMAND ENTRY SIZE (36 BYTES)
*
*-------------------------------------------------------------------*
* EXECUTABLE CSECT                                                  *
*-------------------------------------------------------------------*
IEECVXIT CSECT
         USING IEECVXIT,15
         B     SETUP
         DC    CL32'IEECVXIT-V30 &SYSDATE &SYSTIME'
         DROP  15
SETUP    DS    0H
         STM   14,12,12(13)            SAVE CALLER REGISTERS
         BALR  12,0                    ESTABLISH BASE REGISTER
         USING *,12
*
         LTR   1,1                     VALID OS PARMLIST POINTER?
         BZ    EXIT                    NO, RETURN IMMEDIATELY
         L     6,0(,1)                 R6 -> 136-BYTE EXITPARM
         LTR   6,6                     VALID EXITPARM POINTER?
         BZ    EXIT                    NO, RETURN IMMEDIATELY
         USING EXITPARM,6
*
*-------------------------------------------------------------------*
* STEP 1: COMPUTE TRIMMED MESSAGE LENGTH (1..128) FROM EPXTEXT      *
*-------------------------------------------------------------------*
         LA    10,L'EPXTEXT            START AT END OF 128-BYTE TEXT
         LA    15,EPXTEXT+L'EPXTEXT-1  R15 -> LAST BYTE OF EPXTEXT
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
* STEP 2: STATIC RULE TABLE (SUPPRESS, RE-ROUTE, OR SVC 34 CMD)     *
*-------------------------------------------------------------------*
         LA    9,RULES                 R9 -> FIRST RULE ENTRY
         USING RULEENT,9
RULELOOP DS    0H
         CLI   RLACT,RLACTEN           END OF RULE TABLE?
         BE    ENDRULES                YES, NO RULE MATCHED
         SR    14,14
         IC    14,RLPLEN               R14 = PREFIX LENGTH
         LTR   14,14                   VALID PREFIX LENGTH?
         BNP   NEXTRULE
         CR    10,14                   MESSAGE AT LEAST PREFIX LEN?
         BL    NEXTRULE                NO, SKIP RULE
         BCTR  14,0                    LENGTH - 1 FOR EX CLC
         EX    14,CHKPFIX              COMPARE EPXTEXT AGAINST PREFIX
         BNE   NEXTRULE
*
* RULE MATCHED - APPLY ACTION FLAGS
         TM    RLACT,RLACTSP           SUPPRESS MESSAGE?
         BZ    CHKROUT
         XC    EPXROUT,EPXROUT         EPXROUT = 0 (SUPPRESS WTO)
         B     EXIT                    DO NOT ENQUEUE SUPPRESSED WTO
CHKROUT  DS    0H
         TM    RLACT,RLACTRT           OVERRIDE ROUTING/DESC CODES?
         BZ    CHKCMD
         MVC   EPXROUT,RLROUT          SET NEW ROUTING CODES
         MVC   EPXDESC,RLDESC          SET NEW DESCRIPTOR CODES
CHKCMD   DS    0H
         TM    RLACT,RLACTCM           ISSUE OPERATOR COMMAND (SVC 34)?
         BZ    ENDRULES
         BAL   14,ISSUCMD              EXECUTE COMMAND VIA SVC 34
         B     ENDRULES                ALSO FORWARD WTO TO WTOMON
*
CHKPFIX  CLC   EPXTEXT(0),RLPREFIX     EXECUTED PREFIX COMPARE
*
NEXTRULE DS    0H
         LA    9,RULESIZE(,9)          ADVANCE TO NEXT 24-BYTE RULE
         B     RULELOOP
         DROP  9
*
ENDRULES B     ENQUEUE
*
*-------------------------------------------------------------------*
* STEP 3: ENQUEUE SURVIVING WTO INTO CSA RING BUFFER (CVTUSER)      *
*-------------------------------------------------------------------*
ENQUEUE  DS    0H
         L     2,16                    R2 -> CVT (PSA+X'10')
         L     5,204(,2)               R5 -> CVTUSER (CVT+X'CC')
         LTR   5,5                     IS CSA QUEUE ALLOCATED?
         BZ    EXIT                    NO, STC NOT RUNNING
         USING WTOQHDR,5
         CLC   WQHEYE,=CL4'WTOQ'       VERIFY EYECATCHER
         BNE   EXIT                    INVALID POINTER, ABORT
         L     3,WQHASCB               R3 -> STC_ASCB
         LTR   3,3                     IS WTOMON ACTIVE?
         BZ    EXIT                    NO, SKIP ENQUEUE
*
* ATOMICALLY CLAIM NEXT RING BUFFER SLOT VIA COMPARE-AND-SWAP (CS)
CLAIMLP  DS    0H
         L     7,WQHWRIDX              R7 = CURRENT WRITE_IDX
         LA    8,1(,7)                 R8 = WRITE_IDX + 1
         N     8,=A(SLOTMASK)          WRAP MODULO NUMSLOTS
         C     8,WQHRDIDX              WOULD OVERRUN READ_IDX?
         BE    RINGFULL                YES, INCREMENT DROPPED COUNT
         CS    7,8,WQHWRIDX            ATOMICALLY UPDATE WRITE_IDX
         BNE   CLAIMLP                 CONTENTION, RETRY
*
* COMPUTE SLOT ADDRESS: WQHSLTA + (CLAIMED_IDX * SLOTSIZE)
         LR    8,7                     R8 = CLAIMED WRITE_IDX
         MH    8,=AL2(SLOTSIZE)        MULTIPLY BY SLOTSIZE
         LA    8,WQHSLTA(8)            R8 -> TARGET SLOT IN CSA
         USING WTOSLOT,8
*
* POPULATE SLOT FROM EXITPARM (R6)
         MVC   WSLROUT,EPXROUT         COPY ROUTING CODES
         MVC   WSLDESC,EPXDESC         COPY DESCRIPTOR CODES
         L     2,548                   PSAAOLD (ISSUER ASCB)
         MVC   WSLASID,36(2)           SAVE ISSUER ASID (ASCB+X'24')
         XC    WSLRSV,WSLRSV           ZERO RESERVED HALFWORD
         MVC   WSLTEXT,EPXTEXT         COPY FULL 128B EXITPARM.TEXT
         ST    10,WSLSEQ               STORE TRIMMED LEN IN SEQ LAST
         DROP  8
*
* WAKE UP STARTED TASK VIA REENTRANT CROSS-MEMORY POST (MF=E)
         LA    1,20(,13)               SCRATCH AREA IN CALLER SAVE AREA
         MVC   0(POSTLLEN,1),POSTL     COPY MF=L TEMPLATE TO DYNAMIC
         LA    2,WQHECB                CSA WORK ECB ADDRESS
         L     3,WQHASCB               STC ASCB ADDRESS
         POST  (2),0,ASCB=(3),ERRET=POSTERR,MF=(E,(1))
         B     EXIT
*
RINGFULL DS    0H
         L     7,WQHDROP               CURRENT DROPPED COUNT
         LA    8,1(,7)
         CS    7,8,WQHDROP             ATOMICALLY INCREMENT DROPPED
         BNE   RINGFULL
*
EXIT     DS    0H
         DROP  5,6
         LM    14,12,12(13)            RESTORE CALLER REGISTERS
         BR    14                      RETURN TO IEAVVWTO
*
POSTERR  DS    0H
         BR    14                      RETURN TO MVS POST SUPERVISOR
         EJECT
CMDWKLEN EQU   40                      DYNAMIC WORK AREA FOR SVC 34
*-------------------------------------------------------------------*
* SUBROUTINE: ISSUCMD - ISSUE MGCR (SVC 34) REENTRANTLY             *
* INPUT:  R9  -> MATCHED 24-BYTE RULE ENTRY (RLCMDOFF = CMD OFFSET) *
*         R14 =  RETURN ADDRESS                                     *
*-------------------------------------------------------------------*
ISSUCMD  DS    0H
         USING RULEENT,9
         ST    14,16(,13)              SAVE RETURN ADDR IN R15 SLOT
         LH    3,RLCMDOFF              R3 = BYTE OFFSET IN CMDTBL
         LA    3,CMDTBL(3)             R3 -> 36-BYTE MGCR TEMPLATE
         DROP  9
         USING CMDENT,3
*
         GETMAIN RC,LV=CMDWKLEN        ALLOCATE REENTRANT WORK AREA
         LTR   15,15                   GETMAIN SUCCEEDED?
         BNZ   CMDRET                  NO, SKIP COMMAND SAFELY
         LR    2,1                     R2 -> DYNAMIC MGCR BUFFER
         MVC   0(CMDSIZE,2),CMDENT     COPY LEN+FLAGS+TEXT TO BUFFER
         DROP  3
*
         SR    0,0                     R0 = 0 (CONSOLE ID / UCMID=0)
         LR    1,2                     R1 -> MGCR PARAMETER LIST
         SVC   34                      ISSUE OPERATOR COMMAND (MGCR)
*
         FREEMAIN RC,LV=CMDWKLEN,A=(2) FREE DYNAMIC MGCR BUFFER
CMDRET   DS    0H
         L     14,16(,13)              RESTORE RETURN ADDRESS
         BR    14
         EJECT
*-------------------------------------------------------------------*
* STATIC CONSTANTS, COMMAND TEMPLATES, AND RULE TABLE               *
*-------------------------------------------------------------------*
POSTL    POST  0,ASCB=0,ERRET=POSTERR,MF=L
POSTLLEN EQU   *-POSTL
*
* MGCR COMMAND TEMPLATES (MAPPED BY CMDENT DSECT, 36 BYTES EACH):
*   CMDLEN (2B): TOTAL MGCR LENGTH (4 + COMMAND TEXT LENGTH)
*   CMDFLG (2B): MGCR FLAGS (X'0000')
*   CMDTEXT(32B): COMMAND TEXT (PADDED WITH BLANKS)
CMDTBL   DS    0F
CMDTSO   EQU   *-CMDTBL
         DC    AL2(4+5),XL2'0000',CL32'S TSO'
*
* RULE TABLE (MAPPED BY RULEENT DSECT, 24 BYTES EACH):
*   RLACT   (1B): ACTION FLAGS (RLACTSP / RLACTRT / RLACTCM)
*   RLPLEN  (1B): PREFIX LENGTH (1..16)
*   RLROUT  (2B): NEW ROUTING CODES
*   RLDESC  (2B): NEW DESCRIPTOR CODES
*   RLCMDOFF(2B): BYTE OFFSET INTO CMDTBL (E.G. CMDTSO)
*   RLPREFIX(16B): MESSAGE ID PREFIX
RULES    DS    0F
         DC    AL1(RLACTRT),AL1(7),XL2'FFFF',XL2'FFFF',AL2(0)
         DC    CL16'IEE111I'
*         DC    AL1(RLACTSP),AL1(7),XL2'0000',XL2'0000',AL2(0)
*         DC    CL16'IEF236I'
         DC    AL1(RLACTCM+RLACTRT),AL1(7),XL2'8080',XL2'8080'
         DC    AL2(CMDTSO)
         DC    CL16'IST020I'
         DC    AL1(RLACTEN)            END OF TABLE MARKER
         LTORG
         END   IEECVXIT
