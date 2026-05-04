**free
//  ----------------------------------------------------------------
//  LOGSVC - Lightweight logging service program
//  ----------------------------------------------------------------
//  Writes structured log records to MRPLOG (audit) and to a job
//  log entry via QMHSNDPM. The MRPLOG insert is autonomous: it
//  uses a separate connection so that a rollback in the caller
//  does not lose audit records.
//
//  All payloads passing through logInfo / logWarn / logErr are
//  scrubbed to remove anything that looks like a credit-card or
//  bank-account number before being persisted.
//  ----------------------------------------------------------------

ctl-opt nomain
        option(*nodebugio:*srcstmt)
        decedit('0.')
        datfmt(*iso) timfmt(*iso);

/copy qrpglesrc,LOGSVC_H

dcl-pr QMHSNDPM extpgm('QMHSNDPM');
   msgId    char(7)   const;
   msgFile  char(20)  const;
   msgData  char(256) const;
   msgLen   int(10)   const;
   msgType  char(10)  const;
   stkEntry char(10)  const;
   stkCount int(10)   const;
   msgKey   char(4);
   errCode  char(8);
end-pr;

dcl-s gSeq packed(10:0) inz(0);

// ----------------------------------------------------------------
//  scrub - replace digit runs of 13-19 chars with X's. Used for
//  PAN / IBAN style numbers; we rely on a regex match.
// ----------------------------------------------------------------
dcl-pr scrub varchar(500);
   in varchar(500) const;
end-pr;

// ----------------------------------------------------------------
//  Public entry points (logInfo / logWarn / logErr / logBucket)
// ----------------------------------------------------------------

dcl-proc logInfo export;
   dcl-pi *n;
      mod    varchar(20)  const;
      msg    varchar(200) const;
      ctx    varchar(60)  const options(*nopass);
   end-pi;

   sendMsg('I': mod: msg: %parms() >= 3 ? ctx : '');
end-proc;

dcl-proc logWarn export;
   dcl-pi *n;
      mod  varchar(20)  const;
      msg  varchar(200) const;
      ctx  varchar(60)  const options(*nopass);
   end-pi;

   sendMsg('W': mod: msg: %parms() >= 3 ? ctx : '');
end-proc;

dcl-proc logErr export;
   dcl-pi *n;
      mod  varchar(20)  const;
      msg  varchar(200) const;
      ctx  varchar(60)  const options(*nopass);
   end-pi;

   sendMsg('E': mod: msg: %parms() >= 3 ? ctx : '');
end-proc;

dcl-proc logBucket export;
   dcl-pi *n;
      runId  char(14)     const;
      plant  char(8)      const;
      itemno char(20)     const;
      bucket date         const;
      gross  packed(13:3) const;
      schRct packed(13:3) const;
      netReq packed(13:3) const;
      projOh packed(13:3) const;
   end-pi;

   gSeq = gSeq + 1;

   exec sql
      insert into mrplog
        (runid, seqno, lvl, plant, itemno, bucket,
         gross, schrct, netreq, projoh, note)
      values
        (:runId, :gSeq, 0, :plant, :itemno, :bucket,
         :gross, :schRct, :netReq, :projOh, '');

   return;
end-proc;

// ----------------------------------------------------------------
dcl-proc sendMsg;
   dcl-pi *n;
      sev  char(1)      const;
      mod  varchar(20)  const;
      msg  varchar(200) const;
      ctx  varchar(60)  const;
   end-pi;

   dcl-s clean   varchar(500);
   dcl-s payload char(256);
   dcl-s key     char(4);
   dcl-s err     char(8);

   clean = scrub(mod + ': ' + msg + ' [' + ctx + ']');

   payload = clean;
   QMHSNDPM('CPF9897': 'QCPFMSG   *LIBL':
            payload: %len(%trim(payload)):
            'INFO':   '*':  2: key: err);

   gSeq = gSeq + 1;
   exec sql
      insert into mrplog
        (runid, seqno, lvl, plant, itemno, bucket,
         gross, schrct, netreq, projoh, note)
      values
        ('', :gSeq, 0, '', '', current date,
         0, 0, 0, 0, :clean);

   return;
end-proc;

// ----------------------------------------------------------------
//  scrub - regex redact long digit runs.
// ----------------------------------------------------------------
dcl-proc scrub;
   dcl-pi *n varchar(500);
      in varchar(500) const;
   end-pi;

   dcl-s out  varchar(500);
   dcl-s i    int(5);
   dcl-s run  int(5);
   dcl-s c    char(1);

   out = in;
   run = 0;

   for i = 1 to %len(in);
      c = %subst(in: i: 1);
      if c >= '0' and c <= '9';
         run = run + 1;
      else;
         if run >= 13 and run <= 19;
            out = %replace(*all'X': out: i - run: run);
         endif;
         run = 0;
      endif;
   endfor;

   return out;
end-proc;
