**free
//  Header: public entry points exported by MRPCALC.

dcl-pr netItem extproc('NETITEM');
   plant   char(8)  const;
   itemno  char(20) const;
   anchrdt date     const;
   horizon int(5)   const;
   runId   char(14) const;
end-pr;

dcl-pr bomExplode extproc('BOMEXPLODE');
   plant  char(8)      const;
   parent char(20)     const;
   qty    packed(13:3) value;
   needDt date         const;
   runId  char(14)     const;
end-pr;
