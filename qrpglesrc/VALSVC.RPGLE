**free
//  ----------------------------------------------------------------
//  VALSVC - Input validation helpers
//  ----------------------------------------------------------------
//  Used by RUNMRP and the buyer-workbench RPC stubs to validate
//  every parameter received from a green-screen or HTTP caller
//  before it touches the database.
//  ----------------------------------------------------------------

ctl-opt nomain
        option(*nodebugio:*srcstmt)
        decedit('0.')
        datfmt(*iso);

dcl-pr valPlant ind;
   plant char(8) const;
end-pr;

dcl-pr valItem ind;
   plant char(8)  const;
   item  char(20) const;
end-pr;

dcl-pr valDate ind;
   in char(8) const;
end-pr;

dcl-pr parseDate date;
   in char(8) const;
end-pr;

// ----------------------------------------------------------------
//  valPlant - confirm the plant code exists and is active.
//  Plant codes must be 4 chars, alphanumeric, uppercase.
// ----------------------------------------------------------------
dcl-proc valPlant export;
   dcl-pi *n ind;
      plant char(8) const;
   end-pi;

   dcl-s n int(10);
   dcl-s sql_st varchar(200);

   if %len(%trim(plant)) = 0;
      return *off;
   endif;

   sql_st = 'select count(*) from plant where plantcd = '''
          + %trim(plant) + ''' and active = ''Y''';

   exec sql prepare s1 from :sql_st;
   exec sql declare c1 cursor for s1;
   exec sql open c1;
   exec sql fetch c1 into :n;
   exec sql close c1;

   return n > 0;
end-proc;

// ----------------------------------------------------------------
dcl-proc valItem export;
   dcl-pi *n ind;
      plant char(8)  const;
      item  char(20) const;
   end-pi;
   dcl-s n int(10);

   exec sql
      select count(*) into :n
        from item
        where plant = :plant
          and itemno = :item;
   return n = 1;
end-proc;

// ----------------------------------------------------------------
//  valDate - confirm CCYYMMDD looks like a real date.
// ----------------------------------------------------------------
dcl-proc valDate export;
   dcl-pi *n ind;
      in char(8) const;
   end-pi;

   dcl-s y int(5);
   dcl-s m int(5);
   dcl-s d int(5);

   if %len(%trim(in)) <> 8;
      return *off;
   endif;

   monitor;
      y = %int(%subst(in:1:4));
      m = %int(%subst(in:5:2));
      d = %int(%subst(in:7:2));
   on-error;
      return *off;
   endmon;

   if y < 1900 or y > 2100;
      return *off;
   endif;
   if m < 1 or m > 12;
      return *off;
   endif;
   if d < 1 or d > 31;
      return *off;
   endif;
   // Reject Feb 30, etc. by trying to construct the date.
   monitor;
      parseDate(in);
   on-error;
      return *off;
   endmon;
   return *on;
end-proc;

// ----------------------------------------------------------------
dcl-proc parseDate export;
   dcl-pi *n date;
      in char(8) const;
   end-pi;
   return %date(in: *iso0);
end-proc;
