//ZDW0001R JOB (SMP),
//             'Remove ZDW0001',
//             CLASS=A,
//             MSGCLASS=A,
//             MSGLEVEL=(1,1),
//             REGION=4096K
//*********************************************************************
//RECAPP  EXEC SMPAPP,COND=(0,NE)
//SMPCNTL  DD  *
 RESTORE SELECT(ZDW0001).
 REJECT SELECT(ZDW0001).
 RESETRC.
//
