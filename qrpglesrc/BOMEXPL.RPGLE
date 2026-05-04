**free
//  ----------------------------------------------------------------
//  BOMEXPL - Multi-level bill-of-material explosion
//  ----------------------------------------------------------------
//  Walks the BOM graph from a parent item down to leaf components,
//  applying QTYPER, scrap factor, and date effectivity. Phantom
//  parents (SRCTYP = 'X') are passed through: their components are
//  attached directly to the phantom's parent.
//
//  Output is the WRKDMD work file, keyed by (plant, item, reqdt),
//  which the netting engine MRPCALC reads as dependent demand.
//  ----------------------------------------------------------------

ctl-opt nomain
        option(*nodebugio:*srcstmt)
        decedit('0.')
        datfmt(*iso);

/copy qrpglesrc,LOGSVC_H

dcl-c MAX_DEPTH  20;

// Recursion guard: detects cycles in the BOM graph. We push each
// parent onto the stack on entry and pop on exit; if we see the
// same parent twice in the active call chain, we abort.
dcl-ds stack qualified;
   depth   int(5)   inz(0);
   item    char(20) dim(20);
end-ds;

// ----------------------------------------------------------------
//  bomExplode - public entry point.
//    plant     plant code
//    parent    top-level parent item
//    qty       quantity of `parent` we need to build
//    needDt    date by which `parent` must be available
//    runId     run header for audit logging
// ----------------------------------------------------------------
dcl-pr bomExplode extproc('BOMEXPLODE');
   plant   char(8)      const;
   parent  char(20)     const;
   qty     packed(13:3) value;
   needDt  date         const;
   runId   char(14)     const;
end-pr;

dcl-pr expandLevel;
   plant   char(8)      const;
   parent  char(20)     const;
   qty     packed(13:3) value;
   needDt  date         const;
   runId   char(14)     const;
   level   int(5)       value;
end-pr;

dcl-pr pushFrame ind;
   item char(20) const;
end-pr;

dcl-pr popFrame;
end-pr;

dcl-pr getSrcTyp char(1);
   plant char(8) const;
   item  char(20) const;
end-pr;

dcl-pr writeDepDmd;
   plant  char(8) const;
   item   char(20) const;
   qty    packed(13:3) const;
   reqDt  date    const;
   parent char(20) const;
end-pr;

// ----------------------------------------------------------------
dcl-proc bomExplode export;
   dcl-pi *n;
      plant   char(8)      const;
      parent  char(20)     const;
      qty     packed(13:3) value;
      needDt  date         const;
      runId   char(14)     const;
   end-pi;

   stack.depth = 0;
   expandLevel(plant: parent: qty: needDt: runId: 1);
   return;
end-proc;

// ----------------------------------------------------------------
//  expandLevel - recurse one level deeper.
//
//  Reads BOM rows for `parent` whose effectivity covers `needDt`
//  and recurses on each component. The component's required date
//  is the parent's need date offset by the component's lead time
//  (looked up via the item master), but that offset is applied at
//  the leaf level by MRPCALC — here we propagate the parent's
//  need date unchanged.
// ----------------------------------------------------------------
dcl-proc expandLevel;
   dcl-pi *n;
      plant   char(8)      const;
      parent  char(20)     const;
      qty     packed(13:3) value;
      needDt  date         const;
      runId   char(14)     const;
      level   int(5)       value;
   end-pi;

   dcl-ds bomRow qualified;
      compnt  char(20);
      qtyper  packed(13:6);
      scrap   packed( 7:4);
      seqno   int(5);
   end-ds;

   dcl-s compQty   packed(13:3);
   dcl-s srcTyp    char(1);

   if level > MAX_DEPTH;
      logErr('BOMEXPL': 'max BOM depth exceeded': parent);
      return;
   endif;

   if not pushFrame(parent);
      logErr('BOMEXPL': 'BOM cycle detected': parent);
      return;
   endif;

   exec sql
      declare c1 cursor for
        select compnt, qtyper, scrap, seqno
          from bom
          where plant = :plant
            and parent = :parent
            and :needDt between efffr and effto
          order by seqno;

   exec sql open c1;
   if sqlcode <> 0;
      popFrame();
      return;
   endif;

   dou sqlcode <> 0;
      exec sql fetch c1 into :bomRow;
      if sqlcode <> 0;
         leave;
      endif;

      // Apply scrap factor: we need to issue qtyper*qty *(1+scrap)
      // components for every parent we want to make.
      compQty = qty * bomRow.qtyper * (1 + bomRow.scrap);

      srcTyp = getSrcTyp(plant: bomRow.compnt);

      if srcTyp = 'X';
         // Phantom: skip the WRKDMD insert, just recurse.
         expandLevel(plant: bomRow.compnt: compQty:
                     needDt: runId: level + 1);
      else;
         writeDepDmd(plant: bomRow.compnt: compQty:
                     needDt: parent);

         // Recurse into manufactured sub-assemblies.
         if srcTyp = 'M';
            expandLevel(plant: bomRow.compnt: compQty:
                        needDt: runId: level + 1);
         endif;
      endif;
   enddo;

   exec sql close c1;
   popFrame();
   return;
end-proc;

// ----------------------------------------------------------------
//  pushFrame - returns *off if `item` is already in the active
//  call chain (cycle), otherwise pushes and returns *on.
// ----------------------------------------------------------------
dcl-proc pushFrame;
   dcl-pi *n ind;
      item char(20) const;
   end-pi;

   dcl-s i int(5);

   for i = 1 to stack.depth;
      if stack.item(i) = item;
         return *off;
      endif;
   endfor;

   stack.depth = stack.depth + 1;
   stack.item(stack.depth) = item;
   return *on;
end-proc;

dcl-proc popFrame;
   if stack.depth > 0;
      stack.depth = stack.depth - 1;
   endif;
   return;
end-proc;

// ----------------------------------------------------------------
//  getSrcTyp - lookup helper. Cached implicitly by the SQE plan
//  cache; we don't bother with an in-process cache.
// ----------------------------------------------------------------
dcl-proc getSrcTyp;
   dcl-pi *n char(1);
      plant char(8) const;
      item  char(20) const;
   end-pi;

   dcl-s s char(1);

   exec sql
      select srctyp into :s
        from item
        where plant = :plant and itemno = :item;

   if sqlcode <> 0;
      return 'P';
   endif;
   return s;
end-proc;

// ----------------------------------------------------------------
//  writeDepDmd - append a dependent-demand row to the work file.
// ----------------------------------------------------------------
dcl-proc writeDepDmd;
   dcl-pi *n;
      plant  char(8) const;
      item   char(20) const;
      qty    packed(13:3) const;
      reqDt  date    const;
      parent char(20) const;
   end-pi;

   exec sql
      insert into wrkdmd
        (plant, itemno, reqqty, reqdt, parent)
      values
        (:plant, :item, :qty, :reqDt, :parent);

   return;
end-proc;
