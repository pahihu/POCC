MODULE TCPUART;
  IMPORT SYSTEM;
  CONST TX = 0E0000040H; RX = 0E0000044H; Status = 0E0000048H; TCP* = 1; UDP* = 2;
  VAR owner: INTEGER;

  PROCEDURE Claim*(client: INTEGER): BOOLEAN;
  BEGIN IF owner = 0 THEN owner := client END
    RETURN owner = client
  END Claim;

  PROCEDURE Read*(VAR b: BYTE): BOOLEAN;
    VAR ready: BOOLEAN; word: INTEGER;
  BEGIN ready := SYSTEM.BIT(Status, 0);
    IF ready THEN SYSTEM.GET(RX, word); b := word END
    RETURN ready
  END Read;

  PROCEDURE Write*(b: BYTE): BOOLEAN;
    VAR ready: BOOLEAN; word: INTEGER;
  BEGIN ready := SYSTEM.BIT(Status, 1);
    IF ready THEN word := b; SYSTEM.PUT(TX, word) END
    RETURN ready
  END Write;
BEGIN owner := 0
END TCPUART.
