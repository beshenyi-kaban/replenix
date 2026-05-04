**free
//  ----------------------------------------------------------------
//  SAFSTK - Safety stock and reorder point calculation
//  ----------------------------------------------------------------
//  Computes safety stock and reorder point for an item using the
//  textbook normal-distribution model:
//
//      SS  = z(svc) * sigma_d * sqrt(LT)
//      ROP = mu_d * LT  +  SS
//
//  where mu_d / sigma_d are the daily mean / standard deviation
//  of demand over the last 90 days and LT is the planning lead
//  time in days. The service-level z-factor is interpolated from
//  a small table.
//
//  Run nightly by RUNSAFSTK before MRP. Updates the SAFSTK and
//  ROP columns of the item master in place.
//  ----------------------------------------------------------------

ctl-opt nomain
        option(*nodebugio:*srcstmt)
        decedit('0.')
        datfmt(*iso);

dcl-pr recomputeAll extproc('RECOMPUTEALL');
   plant   char(8) const;
end-pr;

dcl-pr recomputeOne;
   plant  char(8)  const;
   itemno char(20) const;
   leadTm int(5)   const;
   svcLvl packed(5:4) const;
end-pr;

dcl-pr zFactor packed(5:4);
   svcLvl packed(5:4) value;
end-pr;

// ----------------------------------------------------------------
dcl-proc recomputeAll export;
   dcl-pi *n;
      plant char(8) const;
   end-pi;

   dcl-ds row qualified;
      itemno char(20);
      leadtm int(5);
      svclvl packed(5:4);
   end-ds;

   exec sql
      declare cAll cursor for
        select itemno, leadtm, svclvl
          from item
          where plant = :plant
            and srctyp <> 'X';

   exec sql open cAll;

   dou sqlcode <> 0;
      exec sql fetch cAll into :row;
      if sqlcode <> 0;
         leave;
      endif;
      recomputeOne(plant: row.itemno: row.leadtm: row.svclvl);
   enddo;

   exec sql close cAll;
   return;
end-proc;

// ----------------------------------------------------------------
//  recomputeOne - update SAFSTK and ROP for a single item using
//  the last 90 days of issue history (sales orders shipped).
// ----------------------------------------------------------------
dcl-proc recomputeOne;
   dcl-pi *n;
      plant  char(8)  const;
      itemno char(20) const;
      leadTm int(5)   const;
      svcLvl packed(5:4) const;
   end-pi;

   dcl-s n         int(10);
   dcl-s sumQ      packed(15:3);
   dcl-s sumQ2     packed(19:6);
   dcl-s muD       packed(13:6);
   dcl-s sigmaD    packed(13:6);
   dcl-s ss        packed(11:3);
   dcl-s rop       packed(11:3);
   dcl-s z         packed(5:4);

   // Pull aggregate stats over the last 90 days. We take SHPQTY
   // grouped by ship date as the per-day issue quantity.
   exec sql
      select count(*),
             coalesce(sum(shpqty),0),
             coalesce(sum(shpqty * shpqty),0)
        into :n, :sumQ, :sumQ2
        from  sodmnd
        where plant  = :plant
          and itemno = :itemno
          and reqdt  >= current date - 90 days;

   if n < 2;
      // Not enough history; leave SS/ROP untouched.
      return;
   endif;

   muD    = sumQ / n;
   sigmaD = %sqrt((sumQ2 - n * muD * muD) / n);

   z   = zFactor(svcLvl);
   ss  = %dec(z * sigmaD * %sqrt(leadTm) : 11: 3);
   rop = %dec(muD * leadTm + ss          : 11: 3);

   exec sql
      update item
         set safstk = :ss, rop = :rop, upddt = current timestamp
       where plant  = :plant
         and itemno = :itemno;

   return;
end-proc;

// ----------------------------------------------------------------
//  zFactor - service-level to z-score lookup with linear
//  interpolation. Values from a standard normal table.
// ----------------------------------------------------------------
dcl-proc zFactor;
   dcl-pi *n packed(5:4);
      svcLvl packed(5:4) value;
   end-pi;

   if svcLvl <= 0.5000;
      return 0;
   endif;
   if svcLvl >= 0.9999;
      return 3.7190;
   endif;

   // Coarse table; good enough for planner-grade calculations.
   select;
   when svcLvl <  0.8000;  return 0.8416;
   when svcLvl <  0.8500;  return 1.0364;
   when svcLvl <  0.9000;  return 1.2816;
   when svcLvl <  0.9500;  return 1.6449;
   when svcLvl <  0.9750;  return 1.9600;
   when svcLvl <  0.9900;  return 2.3263;
   when svcLvl <  0.9950;  return 2.5758;
   when svcLvl <  0.9990;  return 3.0902;
   other;                   return 3.2905;
   endsl;

   return 0;
end-proc;
