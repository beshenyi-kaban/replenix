--
--  REPLEXP - Stored-procedure entry points exposed for external
--  test harnesses (Python, Java) and for the buyer workbench RPC
--  layer.
--

SET SCHEMA REPLENIX;

------------------------------------------------------------------
--  RUN_MRP - top-level synchronous wrapper around the RUNMRP CL.
------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE RUN_MRP
    ( IN  P_PLANT  CHAR(8)
    , IN  P_DATE   CHAR(8)
    , OUT P_RUNID  CHAR(14)
    , OUT P_NSUG   INTEGER
    )
LANGUAGE SQL
MODIFIES SQL DATA
BEGIN
    DECLARE V_CMD VARCHAR(200);

    SET V_CMD = 'CALL REPLENIX/RUNMRP PARM(''' || P_PLANT
              || ''' ''' || P_DATE || ''')';

    CALL QSYS2.QCMDEXC(V_CMD);

    SELECT MAX(RUNID) INTO P_RUNID FROM MRPRUN WHERE PLANT = P_PLANT;
    SELECT NUMSUG    INTO P_NSUG  FROM MRPRUN WHERE RUNID = P_RUNID;
END;

------------------------------------------------------------------
--  GET_SUGGESTIONS - returns suggestion rows for a given run.
------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE GET_SUGGESTIONS
    ( IN  P_RUNID  CHAR(14) )
DYNAMIC RESULT SETS 1
LANGUAGE SQL
READS SQL DATA
BEGIN
    DECLARE C1 CURSOR WITH RETURN TO CLIENT FOR
        SELECT PLANT, ITEMNO, SUGTYP, SUGQTY, NEEDDT, RELDT, REASON
          FROM SUGORD
          WHERE RUNID = P_RUNID
          ORDER BY PLANT, ITEMNO, NEEDDT;
    OPEN C1;
END;

------------------------------------------------------------------
--  APPROVE_SUGGESTION - mark one suggestion as approved.
--  Granted to BUYER role.
------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE APPROVE_SUGGESTION
    ( IN  P_RUNID  CHAR(14)
    , IN  P_SUGNO  INTEGER
    , IN  P_USER   CHAR(10)
    )
LANGUAGE SQL
MODIFIES SQL DATA
BEGIN
    UPDATE SUGORD
       SET STATUS = 'A',
           REASON = REASON || ' approved by ' || P_USER
     WHERE RUNID = P_RUNID
       AND SUGNO = P_SUGNO;
END;

GRANT EXECUTE ON PROCEDURE RUN_MRP            TO PUBLIC;
GRANT EXECUTE ON PROCEDURE GET_SUGGESTIONS    TO PUBLIC;
GRANT EXECUTE ON PROCEDURE APPROVE_SUGGESTION TO PUBLIC;
