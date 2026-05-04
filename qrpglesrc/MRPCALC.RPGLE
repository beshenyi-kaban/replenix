**free
//  ----------------------------------------------------------------
//  MRPCALC  -  Material requirements planning netting engine
//  ----------------------------------------------------------------
//  Time-phases gross requirements against scheduled receipts and
//  projected on-hand for a single (plant, item) pair, then writes
//  net-requirement records to the suggestion file and an audit
//  trail to MRPLOG.
//
//  Called by MRPDRV after BOM explosion has set the low-level code
//  and aggregated all dependent demand into the WRKDMD work file.
//
//  Author:  REPLENIX team
//  ----------------------------------------------------------------

ctl-opt nomain
        option(*nodebugio:*srcstmt)
        decedit('0.')
        datfmt(*iso) timfmt(*iso);

/copy qrpglesrc,MRPCALC_H
/copy qrpglesrc,LOGSVC_H
/copy qrpglesrc,VALSVC_H

// ---------- Local prototypes ----------

dcl-pr netItem extproc('NETITEM');
   plant      char(8) const;
   itemno     char(20) const;
   anchrdt    date     const;
   horizon    int(5)   const;
   runId      char(14) const;
end-pr;

dcl-pr loadItem ind;
   plant      char(8) const;
   itemno     char(20) const;
end-pr;

dcl-pr projectOH packed(13:3);
   bucketDt   date    const;
end-pr;

dcl-pr applyLotSize packed(13:3);
   netReq     packed(13:3) value;
   policy     char(3)      const;
end-pr;

dcl-pr writeSugg;
   plant     char(8) const;
   itemno    char(20) const;
   needDt    date     const;
   qty       packed(13:3) const;
   reason    varchar(120) const;
   runId     char(14) const;
end-pr;

dcl-pr addBuckets date;
   base   date  value;
   days   int(5) value;
end-pr;

// ---------- Module-scope state ----------

dcl-ds itemRec qualified;
   plant     char(8);
   itemno    char(20);
   lotPol    char(3);
   lotSiz    packed(11:3);
   minQty    packed(11:3);
   maxQty    packed(11:3);
   multQty   packed(11:3);
   leadTm    int(5);
   safLtm    int(5);
   safStk    packed(11:3);
   eoq       packed(11:3);
   uCost     packed(15:4);
   hCost     packed( 7:4);
   oCost     packed(11:4);
   svcLvl    packed( 5:4);
   srcTyp    char(1);
end-ds;

dcl-s gOnHand   packed(13:3);
dcl-s gAlloc    packed(13:3);
dcl-s gRunId    char(14);
dcl-s gAnchor   date;
dcl-s gHorizon  int(5);

dcl-c BUCKET_DAYS  7;     // weekly buckets

// ----------------------------------------------------------------
//  netItem - main entry: net the requirements for one item.
// ----------------------------------------------------------------
dcl-proc netItem export;
   dcl-pi *n;
      plant      char(8) const;
      itemno     char(20) const;
      anchrdt    date     const;
      horizon    int(5)   const;
      runId      char(14) const;
   end-pi;

   dcl-s bucket   date;
   dcl-s endDt    date;
   dcl-s gross    packed(13:3);
   dcl-s schRct   packed(13:3);
   dcl-s projOh   packed(13:3);
   dcl-s netReq   packed(13:3);
   dcl-s sugQty   packed(13:3);
   dcl-s relDt    date;
   dcl-s i        int(5);

   gRunId  = runId;
   gAnchor = anchrdt;
   gHorizon = horizon;

   if not loadItem(plant: itemno);
      logWarn('MRPCALC': 'item not found, skipped': itemno);
      return;
   endif;

   // Initial projected on-hand = unrestricted stock minus already
   // allocated quantity. Quality-hold inventory is excluded by the
   // SQL view that backs loadItem.
   projOh = gOnHand - gAlloc;

   bucket = anchrdt;
   endDt  = addBuckets(anchrdt: horizon);

   // Walk planning buckets in chronological order.
   dow bucket <= endDt;

      gross  = grossDemand(plant: itemno: bucket);
      schRct = schedReceipts(plant: itemno: bucket);

      // Project on-hand BEFORE meeting demand: scheduled receipts
      // arrive at the start of the bucket, demand is consumed
      // during the bucket.
      projOh = projOh + schRct - gross;

      // Trigger replenishment when projected on-hand falls below
      // the safety-stock floor. Net requirement is the gap to be
      // covered by a planned order.
      if projOh < itemRec.safStk;
         netReq = itemRec.safStk - projOh;
         sugQty = applyLotSize(netReq: itemRec.lotPol);

         //  Release date = need date - planning lead time. The
         //  release date is what the buyer sees as the "order by"
         //  date on the suggestion.
         relDt = addBuckets(bucket: -itemRec.leadTm);

         writeSugg(plant: itemno: bucket: sugQty:
                   'NETREQ from MRPCALC': runId);

         // The suggested order arrives in this bucket, so add it
         // back to projected on-hand for the next iteration.
         projOh = projOh + sugQty;
      endif;

      logBucket(runId: plant: itemno: bucket:
                gross: schRct: netReq: projOh);

      bucket = addBuckets(bucket: BUCKET_DAYS);
   enddo;

   return;
end-proc;

// ----------------------------------------------------------------
//  loadItem - fetch the item-master row, populate itemRec and the
//  global on-hand / allocated totals.
// ----------------------------------------------------------------
dcl-proc loadItem;
   dcl-pi *n ind;
      plant      char(8) const;
      itemno     char(20) const;
   end-pi;

   exec sql
      select  plant, itemno, lotpol, lotsiz, minqty, maxqty,
              multqty, leadtm, safltm, safstk, eoq, ucost,
              hcost, ocost, svclvl, srctyp
        into :itemRec
        from  item
        where plant = :plant
          and itemno = :itemno
        with ur;

   if sqlcode <> 0;
      return *off;
   endif;

   // Sum unrestricted on-hand and total allocated across all
   // stocking locations for this plant/item.
   exec sql
      select coalesce(sum(onhand),0),
             coalesce(sum(allocd),0)
        into :gOnHand, :gAlloc
        from  invbal
        where plant = :plant
          and itemno = :itemno;

   return *on;
end-proc;

// ----------------------------------------------------------------
//  grossDemand - aggregate dependent + independent demand falling
//  due in [bucket, bucket + BUCKET_DAYS).
//
//  Forecast rows are bucketed by week-ending date (Saturday); we
//  pick rows whose week ends within the planning bucket. Sales
//  orders use REQDT directly. Forecast consumption (CONSQTY) has
//  already reduced the published forecast.
// ----------------------------------------------------------------
dcl-proc grossDemand;
   dcl-pi *n packed(13:3);
      plant     char(8) const;
      itemno    char(20) const;
      bucketDt  date    const;
   end-pi;

   dcl-s endDt   date;
   dcl-s fcQty   packed(13:3);
   dcl-s soQty   packed(13:3);
   dcl-s depQty  packed(13:3);

   endDt = addBuckets(bucketDt: BUCKET_DAYS);

   // Forecast: net of consumption.
   exec sql
      select coalesce(sum(fcstqty - consqty),0)
        into :fcQty
        from  forecst
        where plant  = :plant
          and itemno = :itemno
          and wkendt between :bucketDt and :endDt;

   // Sales-order demand due in the bucket.
   exec sql
      select coalesce(sum(reqqty - shpqty),0)
        into :soQty
        from  sodmnd
        where plant  = :plant
          and itemno = :itemno
          and reqdt  between :bucketDt and :endDt;

   // Dependent demand from the BOM-explosion work file.
   exec sql
      select coalesce(sum(reqqty),0)
        into :depQty
        from  wrkdmd
        where plant  = :plant
          and itemno = :itemno
          and reqdt  between :bucketDt and :endDt;

   return fcQty + soQty + depQty;
end-proc;

// ----------------------------------------------------------------
//  schedReceipts - sum open scheduled receipts (POs/MOs) due in
//  the bucket.
// ----------------------------------------------------------------
dcl-proc schedReceipts;
   dcl-pi *n packed(13:3);
      plant     char(8) const;
      itemno    char(20) const;
      bucketDt  date    const;
   end-pi;

   dcl-s endDt   date;
   dcl-s qty     packed(13:3);

   endDt = addBuckets(bucketDt: BUCKET_DAYS);

   exec sql
      select coalesce(sum(openqty),0)
        into :qty
        from  openord
        where plant  = :plant
          and itemno = :itemno
          and status = 'OP'
          and duedt  between :bucketDt and :endDt;

   return qty;
end-proc;

// ----------------------------------------------------------------
//  applyLotSize - convert a raw net requirement into a suggested
//  order quantity using the item's lot-sizing policy.
//
//    L4L  Lot-for-lot (default)
//    FOQ  Fixed order quantity (LOTSIZ)
//    EOQ  Wilson EOQ; falls back to L4L if cost data missing
//    POS  Period of supply (LOTSIZ = number of buckets)
//
//  All policies honour MIN/MAX/MULT constraints from the item
//  master.
// ----------------------------------------------------------------
dcl-proc applyLotSize;
   dcl-pi *n packed(13:3);
      netReq   packed(13:3) value;
      policy   char(3)      const;
   end-pi;

   dcl-s qty       packed(13:3);
   dcl-s annDmd    packed(13:3);
   dcl-s eoqCalc   packed(13:3);

   select;
   when policy = 'L4L';
      qty = netReq;

   when policy = 'FOQ';
      qty = itemRec.lotSiz;
      // If a single FOQ lot does not cover demand, round up.
      if qty < netReq and qty > 0;
         qty = %dec(%int(netReq / qty) * qty + qty: 13: 3);
      endif;

   when policy = 'EOQ';
      // Wilson EOQ:  Q = sqrt( 2 * D * S / H )
      //   D = annual demand   (units/yr)
      //   S = ordering cost   (per PO)
      //   H = holding cost    (per unit per yr)  = HCOST * UCOST
      annDmd = annualDemand();
      if annDmd > 0 and itemRec.uCost > 0;
         eoqCalc = %dec(%sqrt(2 * annDmd * itemRec.oCost
                              / (itemRec.hCost * itemRec.uCost))
                       : 13: 3);
         qty = eoqCalc;
      else;
         qty = netReq;
      endif;

   when policy = 'POS';
      // Period of supply: cover N buckets of forward demand.
      qty = netReq * itemRec.lotSiz;

   other;
      qty = netReq;
   endsl;

   // Apply min / max / multiple constraints.
   if itemRec.minQty > 0 and qty < itemRec.minQty;
      qty = itemRec.minQty;
   endif;
   if itemRec.maxQty > 0 and qty > itemRec.maxQty;
      qty = itemRec.maxQty;
   endif;
   if itemRec.multQty > 1;
      qty = %dec(%int(qty / itemRec.multQty) * itemRec.multQty
                : 13: 3);
   endif;

   return qty;
end-proc;

// ----------------------------------------------------------------
//  annualDemand - rolling 12-month demand used by EOQ.
// ----------------------------------------------------------------
dcl-proc annualDemand;
   dcl-pi *n packed(13:3) end-pi;
   dcl-s qty packed(13:3);

   exec sql
      select coalesce(sum(reqqty),0)
        into :qty
        from  sodmnd
        where plant  = :itemRec.plant
          and itemno = :itemRec.itemno
          and reqdt  >= current date - 12 months;

   return qty;
end-proc;

// ----------------------------------------------------------------
//  writeSugg - insert a suggestion row.
//
//  SUGNO is assigned by an identity-style sequence we maintain on
//  the run header (NUMSUG). The increment is not commitment-bound
//  because the SUGORD insert is itself committed at end of run.
// ----------------------------------------------------------------
dcl-proc writeSugg;
   dcl-pi *n;
      plant     char(8) const;
      itemno    char(20) const;
      needDt    date     const;
      qty       packed(13:3) const;
      reason    varchar(120) const;
      runId     char(14) const;
   end-pi;

   dcl-s sugNo   int(10);
   dcl-s sugTyp  char(1);
   dcl-s relDt   date;

   if itemRec.srcTyp = 'M';
      sugTyp = 'M';
   else;
      sugTyp = 'P';
   endif;

   relDt = addBuckets(needDt: -itemRec.leadTm);

   exec sql
      update  mrprun
         set  numsug = numsug + 1
       where  runid  = :runId;

   exec sql
      select  numsug into :sugNo
        from  mrprun
        where runid = :runId;

   exec sql
      insert into sugord
        (runid, plant, sugno, itemno, sugtyp, sugqty,
         needdt, reldt, reason)
      values
        (:runId, :plant, :sugNo, :itemno, :sugTyp, :qty,
         :needDt, :relDt, :reason);

   return;
end-proc;

// ----------------------------------------------------------------
//  addBuckets - add `days` calendar days to `base`.
//
//  Used everywhere we cross a bucket boundary. Wrapper so we can
//  switch to a working-day calendar later without touching every
//  call site.
// ----------------------------------------------------------------
dcl-proc addBuckets;
   dcl-pi *n date;
      base date  value;
      days int(5) value;
   end-pi;

   return base + %days(days);
end-proc;
