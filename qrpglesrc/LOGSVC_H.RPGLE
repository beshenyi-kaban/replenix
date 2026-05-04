**free
//  Header: LOGSVC service-program prototypes.

dcl-pr logInfo extproc('LOGINFO');
   mod varchar(20)  const;
   msg varchar(200) const;
   ctx varchar(60)  const options(*nopass);
end-pr;

dcl-pr logWarn extproc('LOGWARN');
   mod varchar(20)  const;
   msg varchar(200) const;
   ctx varchar(60)  const options(*nopass);
end-pr;

dcl-pr logErr extproc('LOGERR');
   mod varchar(20)  const;
   msg varchar(200) const;
   ctx varchar(60)  const options(*nopass);
end-pr;

dcl-pr logBucket extproc('LOGBUCKET');
   runId  char(14)     const;
   plant  char(8)      const;
   itemno char(20)     const;
   bucket date         const;
   gross  packed(13:3) const;
   schRct packed(13:3) const;
   netReq packed(13:3) const;
   projOh packed(13:3) const;
end-pr;
