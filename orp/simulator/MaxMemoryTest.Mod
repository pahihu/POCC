MODULE MaxMemoryTest;
  IMPORT Main, MainDebug, Out, Storage, UART, SYSTEM;
  CONST StackRegister = 14; Switches = -60;
    SmallRAM = 1C000H; LargeRAM = 800000H;
    SmallHeap = 16 * 1024; LargeHeap = 8000 * 1024;
    LowWord = 1B000H; HighWord = 7FB000H;
  TYPE HeapBlock = POINTER TO RECORD bytes: ARRAY 128 * 1024 OF BYTE END;
  VAR sp, stackTop, memoryTop, expected, value: INTEGER;
    block: HeapBlock;
BEGIN
  Out.Init(UART.PutCh);
  expected := SmallRAM;
  IF SYSTEM.BIT(Switches, 1) THEN expected := LargeRAM END;
  SYSTEM.GET(12, memoryTop); SYSTEM.GET(24, stackTop);
  ASSERT((memoryTop = expected) & (Main.MemLim = memoryTop));
  ASSERT(Main.stackOrg = stackTop);
  sp := SYSTEM.REG(StackRegister);
  ASSERT((sp <= stackTop) & (sp >= stackTop - 256));
  ASSERT(Storage.heapOrg = stackTop);
  IF SYSTEM.BIT(Switches, 0) THEN ASSERT((stackTop = memoryTop) & (Storage.heapLim = Storage.heapOrg))
  ELSIF memoryTop = LargeRAM THEN
    ASSERT(memoryTop - stackTop = LargeHeap);
    NEW(block);
    block.bytes[0] := 17;
    block.bytes[LEN(block.bytes) - 1] := 23;
    ASSERT((block.bytes[0] = 17) & (block.bytes[LEN(block.bytes) - 1] = 23));
    ASSERT((Storage.allocated >= 128 * 1024 + 8) & (Storage.heapLim < memoryTop))
  ELSE ASSERT(memoryTop - stackTop = SmallHeap)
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
