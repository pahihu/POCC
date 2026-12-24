MODULE Coroutines;
  IMPORT Main;

  CONST MinStkSize* = 1024;
    StackScale* = 4;

  TYPE Coroutine* = INTEGER;
    Proc* = PROCEDURE;
    TransferProc* = PROCEDURE(VAR from: Coroutine; to: Coroutine);

  PROCEDURE CoroCurrent ["comstime_coro_current"](VAR ctx: Coroutine): INTEGER;
  PROCEDURE CoroNew ["comstime_coro_new"](proc: Proc; VAR stk: ARRAY OF BYTE; VAR ctx: Coroutine): INTEGER;
  PROCEDURE Transfer ["comstime_coro_transfer"](from, to: Coroutine);

  PROCEDURE Current*(): Coroutine;
    VAR ctx, rc: INTEGER;
  BEGIN rc := CoroCurrent(ctx); ASSERT(rc = 0)
    RETURN ctx
  END Current;

  PROCEDURE New*(proc: Proc; VAR stk: ARRAY OF BYTE; VAR coro: Coroutine);
    VAR rc: INTEGER;
  BEGIN ASSERT(LEN(stk) >= MinStkSize);
    rc := CoroNew(proc, stk, coro); ASSERT(rc = 0)
  END New;

  PROCEDURE FastTransfer*(VAR from: Coroutine; to: Coroutine);
  BEGIN Transfer(from, to)
  END FastTransfer;

  PROCEDURE Restart*(entry: Proc);
    (*Abandoning an interrupted context would retain Handler mode.*)
  BEGIN Main.Abort
  END Restart;
END Coroutines.
