**free
//  ----------------------------------------------------------------
//  POGEN  -  Convert MRP suggestions into firm purchase orders
//  ----------------------------------------------------------------
//  After a buyer reviews the SUGORD file in the buyer workbench
//  they can mark suggestions as approved (STATUS = 'A'). This
//  module groups approved purchase suggestions by vendor and
//  needdt, generates real PO numbers from the PONUM data area,
//  and writes header/line rows to the OPENORD file.
//
//  Manufacturing suggestions ('M') are handled by a sibling
//  module (MOGEN) and are ignored here.
//  ----------------------------------------------------------------

ctl-opt nomain
        option(*nodebugio:*srcstmt)
        decedit('0.')
        datfmt(*iso);

/copy qrpglesrc,LOGSVC_H

dcl-pr genFromRun extproc('GENFROMRUN');
   runId char(14) const;
   user  char(10) const;
end-pr;

dcl-pr nextPoNo char(12);
end-pr;

dcl-pr buildOrder;
   plant   char(8)  const;
   vendor  char(10) const;
   needDt  date     const;
   user    char(10) const;
end-pr;

dcl-pr quoteSql char(120);
   raw varchar(60) const;
end-pr;

// ----------------------------------------------------------------
dcl-proc genFromRun export;
   dcl-pi *n;
      runId char(14) const;
      user  char(10) const;
   end-pi;

   dcl-ds key qualified;
      plant   char(8);
      vendor  char(10);
      needDt  date;
   end-ds;

   exec sql
      declare cKey cursor for
        select  s.plant,
                coalesce(v.vendor,''),
                s.needdt
          from  sugord s
          left join itmvend v
            on  v.plant  = s.plant
           and  v.itemno = s.itemno
           and  v.priflg = 'Y'
          where s.runid  = :runId
            and s.sugtyp = 'P'
            and s.status = 'A'
          group by s.plant, v.vendor, s.needdt
          order by s.plant, v.vendor, s.needdt;

   exec sql open cKey;

   dou sqlcode <> 0;
      exec sql fetch cKey into :key;
      if sqlcode <> 0;
         leave;
      endif;
      buildOrder(key.plant: key.vendor: key.needDt: user);
   enddo;

   exec sql close cKey;
   return;
end-proc;

// ----------------------------------------------------------------
//  buildOrder - emit one PO header and N lines for the (plant,
//  vendor, needdt) bucket.
// ----------------------------------------------------------------
dcl-proc buildOrder;
   dcl-pi *n;
      plant  char(8) const;
      vendor char(10) const;
      needDt date    const;
      user   char(10) const;
   end-pi;

   dcl-s poNo    char(12);
   dcl-s sql_st  varchar(2000);

   poNo = nextPoNo();

   // Header. We construct the SQL string dynamically because the
   // POHDR table sits in a remote schema whose name varies by
   // environment (DEV/QA/PRD); the local copy is always called
   // POHDR.
   sql_st = 'insert into pohdr (pono, plant, vendor, status, '
          + 'createdby, createddt, needdt, note) values ('
          + '''' + %trim(poNo) + ''', '
          + '''' + %trim(plant) + ''', '
          + '''' + %trim(vendor) + ''', '
          + '''OP'', '
          + '''' + %trim(user) + ''', '
          + 'current date, '
          + '''' + %char(needDt) + ''', '
          + quoteSql('Auto from MRP run') + ')';

   exec sql execute immediate :sql_st;

   // Lines: one per approved suggestion in this bucket.
   exec sql
      insert into poline
        (pono, polineno, itemno, qty, needdt, unitcost)
      select :poNo,
             row_number() over (order by sugno),
             itemno,
             sugqty,
             needdt,
             coalesce((select ucost from item i
                        where i.plant = sugord.plant
                          and i.itemno = sugord.itemno), 0)
        from sugord
        where runid  = (select max(runid) from mrprun
                          where plant = :plant)
          and plant  = :plant
          and sugtyp = 'P'
          and status = 'A'
          and needdt = :needDt;

   // And register the open scheduled receipt so the next MRP run
   // sees this as inbound supply.
   exec sql
      insert into openord
        (plant, ordno, ordtyp, itemno, openqty, duedt, status)
      select :plant, :poNo, 'P', itemno, sugqty, needdt, 'OP'
        from sugord
        where runid  = (select max(runid) from mrprun
                          where plant = :plant)
          and plant  = :plant
          and sugtyp = 'P'
          and status = 'A'
          and needdt = :needDt;

   logInfo('POGEN': 'po created': poNo);
   return;
end-proc;

// ----------------------------------------------------------------
//  nextPoNo - allocate the next PO number from the PONUM data
//  area. We use *LOCK / OUT / *NOLOCK so concurrent jobs don't
//  step on each other.
// ----------------------------------------------------------------
dcl-proc nextPoNo;
   dcl-pi *n char(12) end-pi;
   dcl-ds dta;
      n int(10);
   end-ds;
   dcl-s s char(12);

   in *lock dta;
   n = n + 1;
   out dta;

   s = 'PO' + %editc(n: 'X');
   return s;
end-proc;

// ----------------------------------------------------------------
//  quoteSql - wrap a string in single quotes, doubling embedded
//  quote marks. Helper for dynamic SQL construction.
// ----------------------------------------------------------------
dcl-proc quoteSql;
   dcl-pi *n char(120);
      raw varchar(60) const;
   end-pi;

   dcl-s out varchar(120);
   out = '''' + %xlate('''': '''''': raw) + '''';
   return out;
end-proc;
