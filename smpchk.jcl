//SMPCHK   JOB (ACCT),'CHECK IEECVXIT SMP',CLASS=A,MSGCLASS=X
//*===================================================================*
//* LIST THE MOD ENTRY FOR IEECVXIT IN SMP CDS                        *
//*===================================================================*
//LISTMOD  EXEC PGM=HMASMP,REGION=4096K
//SYSPRINT DD SYSOUT=*
//SMPCDS   DD DSN=SYS1.SMPCDS,DISP=SHR
//SMPLOG   DD DUMMY
//SMPOUT   DD SYSOUT=*
//SMPPTS   DD DSN=SYS1.SMPPTS,DISP=SHR
//SMPCNTL  DD *
  LIST CDS MOD(IEECVXIT).
/*
