MODULE BootChain;
  IMPORT SYSTEM;

  CONST
    RAM* = 1C000H; Limit* = 1B800H; PROM = 0FFE000H;
    Data = -48; Control = -44; Ordinal = 9; WordMode = 25;
  TYPE Loader = PROCEDURE(block, words, ramTop: INTEGER);
    ResetProc = PROCEDURE;

  PROCEDURE* Load(block, words, ramTop: INTEGER);
    (*Relocated leaf. No calls, globals, stack frame or absolute code pointers.
      Card is already initialized for block addressing. Load whole blocks.*)
    VAR dst, stop, i, b, x, left: INTEGER;
  BEGIN
    dst := 0;
    WHILE dst < words DO
      SYSTEM.PUT(Control, Ordinal);
      SYSTEM.PUT(Data, -1); REPEAT UNTIL SYSTEM.BIT(Control, 0);
      i := 6;
      REPEAT
        IF i = 6 THEN b := 51H
        ELSIF i = 1 THEN b := -1
        ELSE b := ROR(block, (i-2)*8)
        END;
        SYSTEM.PUT(Data, b); REPEAT UNTIL SYSTEM.BIT(Control, 0);
        DEC(i)
      UNTIL i = 0;
      left := 32;
      REPEAT
        SYSTEM.PUT(Data, -1); REPEAT UNTIL SYSTEM.BIT(Control, 0);
        SYSTEM.GET(Data, x); DEC(left)
      UNTIL (left = 0) OR (x < 80H);
      IF x # 0 THEN LED(225); REPEAT UNTIL FALSE END;
      left := 60000;
      REPEAT
        SYSTEM.PUT(Data, -1); REPEAT UNTIL SYSTEM.BIT(Control, 0);
        SYSTEM.GET(Data, x); DEC(left)
      UNTIL (left = 0) OR (x # 0FFH);
      IF x # 0FEH THEN LED(226); REPEAT UNTIL FALSE END;
      SYSTEM.PUT(Control, WordMode); stop := dst + 512;
      REPEAT
        SYSTEM.PUT(Data, -1); REPEAT UNTIL SYSTEM.BIT(Control, 0);
        SYSTEM.GET(Data, x); SYSTEM.PUT(dst, x); INC(dst, 4)
      UNTIL dst = stop;
      SYSTEM.PUT(Control, Ordinal);
      FOR i := 1 TO 2 DO
        SYSTEM.PUT(Data, -1); REPEAT UNTIL SYSTEM.BIT(Control, 0)
      END;
      SYSTEM.PUT(Control, 8);
      SYSTEM.PUT(Data, -1); REPEAT UNTIL SYSTEM.BIT(Control, 0);
      INC(block)
    END;
    SYSTEM.PUT(12, ramTop); SYSTEM.PUT(24, ramTop);
    SYSTEM.LDREG(12, 20H); SYSTEM.LDREG(14, ramTop); SYSTEM.LDREG(15, 0)
  END Load;

  PROCEDURE* EndLoad;
  BEGIN
  END EndLoad;

  PROCEDURE Start*(sector, length: INTEGER);
    VAR first, count, ramTop: INTEGER; run: Loader;
  BEGIN
    first := SYSTEM.ADR(Load); count := SYSTEM.ADR(EndLoad) - first;
    ASSERT((count > 0) & (count <= RAM - Limit));
    ASSERT((length > 0) & (length <= Limit));
    SYSTEM.LDPSR(0);
    SYSTEM.COPY(first, Limit, count DIV 4);
    first := Limit; run := SYSTEM.VAL(Loader, first);
    SYSTEM.GET(12, ramTop);
    run(LSL(sector, 1), ((length + 511) DIV 512) * 512, ramTop)
  END Start;

  PROCEDURE Reboot*;
    VAR reset: ResetProc; address: INTEGER;
  BEGIN
    SYSTEM.LDPSR(0); address := PROM; reset := SYSTEM.VAL(ResetProc, address); reset
  END Reboot;

END BootChain.
