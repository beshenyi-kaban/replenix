**free
//  ----------------------------------------------------------------
//  NETDRV - Driver: walks every planned item in low-level-code
//  order and calls MRPCALC.netItem for each.
//
//  Low-level code is recomputed by EXPLDRV before this runs.
//  Items at LLC=0 (top-level finished goods) net first; deepest
//  components net last so dependent demand has been propagated.
//  ----------------------------------------------------------------

ctl-opt main(main)
        option(*nodebugio:*srcstmt)
        decedit('0.')
        datfmt(*iso);

/copy qrpglesrc,MRPCALC_H
/copy qrpglesrc,VALSVC_H
/copy qrpglesrc,LOGSVC_H

dcl-proc main;
   dcl-pi *n;
      plant   char(8) const;
      anchor  char(8) const;
      runId   char(14) const;
   end-pi;

   dcl-ds row qualified;
      itemno char(20);
      llc    int(5);
   end-ds;

   dcl-s anchorDt date;

   if not valDate(anchor);
      logErr('NETDRV': 'invalid anchor date': anchor);
      return;
   endif;

   anchorDt = parseDate(anchor);

   exec sql
      declare cN cursor for
        select itemno, llc
          from item
          where plant = :plant
          order by llc desc;

   exec sql open cN;
   dou sqlcode <> 0;
      exec sql fetch cN into :row;
      if sqlcode <> 0;
         leave;
      endif;
      netItem(plant: row.itemno: anchorDt: 365: runId);
   enddo;
   exec sql close cN;

   return;
end-proc;
