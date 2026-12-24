MODULE Coroutines;
  IMPORT SYSTEM, Main;
  
  CONST
    SP = 14;
    MinStkSize* = 256;
    StackScale* = 1;
  
  TYPE
    Coroutine* = INTEGER;
    Proc* = PROCEDURE;
    TransferProc* = PROCEDURE(VAR from: Coroutine; to: Coroutine);
    (*TransferProc* = PROCEDURE(VAR from, to: Coroutine);*)
      
  VAR
    adr: INTEGER;
    FastTransfer*: TransferProc;

  PROCEDURE Current*(): Coroutine;
  BEGIN
    RETURN SYSTEM.REG(SP) + 8
  END Current;
  
  PROCEDURE New*(proc: Proc; VAR stk: ARRAY OF BYTE; VAR coro: Coroutine);
  BEGIN
    ASSERT((LEN(stk) MOD 4 = 0) & (SYSTEM.ADR(stk) MOD 4 = 0));
    coro := SYSTEM.ADR(stk) + LEN(stk) - 12;
    SYSTEM.PUT(coro, SYSTEM.VAL(INTEGER, proc))
  END New;
  
  PROCEDURE Transfer*(VAR from: Coroutine; to: Coroutine);
  BEGIN
    from := SYSTEM.REG(SP);
    SYSTEM.LDREG(SP, to)
  END Transfer;

  PROCEDURE* Restart*(entry: Proc);
  BEGIN SYSTEM.LDREG(SP, Main.stackOrg); SYSTEM.LDREG(15, SYSTEM.VAL(INTEGER, entry))
  END Restart;

BEGIN
adr := SYSTEM.ADR($
0C 00 E9 4E
00 00 E0 AF
00 00 00 AE
01 00 00 0E
00 00 E0 8F
0C 00 E8 4E
0F 00 00 C7$);
FastTransfer := SYSTEM.VAL(TransferProc, adr);
END Coroutines.
(* vim:set ts=2 sw=2 et: *)
