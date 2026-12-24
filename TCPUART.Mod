MODULE TCPUART;
  IMPORT SYSTEM;
  CONST data = -24; status = -20;

  PROCEDURE Read*(VAR b: BYTE): BOOLEAN;
    VAR ready: BOOLEAN;
  BEGIN ready := SYSTEM.BIT(status, 0);
    IF ready THEN SYSTEM.GET(data, b) END
    RETURN ready
  END Read;

  PROCEDURE Write*(b: BYTE): BOOLEAN;
    VAR ready: BOOLEAN;
  BEGIN ready := SYSTEM.BIT(status, 1);
    IF ready THEN SYSTEM.PUT(data, b) END
    RETURN ready
  END Write;
END TCPUART.
