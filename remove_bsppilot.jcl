//ZDW0001 JOB  (SMP),
//             'Remove ZUM0003',
//             CLASS=A,
//             MSGCLASS=A,
//             MSGLEVEL=(1,1),
//             REGION=4096K
//*********************************************************************
//RECAPP  EXEC SMPAPP,COND=(0,NE)
//SMPCNTL  DD  *
 RESTORE SELECT(ZUM0003).
 REJECT SELECT(ZUM0003).
 RESETRC.
//
