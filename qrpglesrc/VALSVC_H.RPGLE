**free
//  Header: input-validation helpers.

dcl-pr valPlant ind;
   plant char(8) const;
end-pr;

dcl-pr valItem ind;
   plant char(8)  const;
   item  char(20) const;
end-pr;

dcl-pr valDate ind;
   in char(8) const;       // CCYYMMDD
end-pr;

dcl-pr parseDate date;
   in char(8) const;
end-pr;
