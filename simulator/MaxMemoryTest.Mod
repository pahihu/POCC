MODULE MaxMemoryTest;
  IMPORT Main, MainDebug, Out, UART, SYSTEM;
  CONST StackRegister = 14; Switches = -60;
    SmallRAM = 1C000H; LargeRAM = 800000H; HeapSize = 4000H;
    LowWord = 1B000H; HighWord = 7FB000H;
  VAR sp, stackTop, memoryTop, expected, value: INTEGER;
BEGIN
  Out.Init(UART.PutCh);
  expected := SmallRAM;
  IF SYSTEM.BIT(Switches, 1) THEN expected := LargeRAM END;
  SYSTEM.GET(12, memoryTop); SYSTEM.GET(24, stackTop);
  ASSERT((memoryTop = expected) & (Main.MemLim = memoryTop));
  ASSERT(Main.stackOrg = stackTop);
  sp := SYSTEM.REG(StackRegister);
  ASSERT((sp <= stackTop) & (sp >= stackTop - 256));
  IF SYSTEM.BIT(Switches, 0) THEN ASSERT(stackTop = memoryTop)
  ELSE ASSERT(stackTop = memoryTop - HeapSize)
  END;
  IF memoryTop = LargeRAM THEN
    (*These addresses have the same cache index but different tags.*)
    SYSTEM.PUT(LowWord, 12345678H);
    SYSTEM.PUT(HighWord, 32107654H);
    SYSTEM.PUT(HighWord + 1, SYSTEM.VAL(BYTE, 0ABH));
    SYSTEM.GET(LowWord, value); ASSERT(value = 12345678H);
    SYSTEM.GET(HighWord, value); ASSERT(value = 3210AB54H)
  ELSIF stackTop = SmallRAM THEN
    SYSTEM.PUT(LowWord, 12345678H);
    SYSTEM.GET(LowWord, value); ASSERT(value = 12345678H)
  END;
  Out.String("MaxMemoryTest PASS"); Out.Ln
END MaxMemoryTest.
