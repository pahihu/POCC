MODULE Coroutines;
  CONST MinStkSize* = 32768; StackScale* = 128;
  TYPE Coroutine* = INTEGER; Proc* = PROCEDURE;
  PROCEDURE Current* ["host_coro_current_value"](): Coroutine;
  PROCEDURE New* ["host_coro_make"](proc: Proc; VAR stk: ARRAY OF BYTE; VAR coro: Coroutine);
  PROCEDURE FastTransfer* ["host_coro_transfer"](VAR from: Coroutine; to: Coroutine);
  PROCEDURE Transfer*(VAR from: Coroutine; to: Coroutine);
  BEGIN FastTransfer(from, to)
  END Transfer;
  PROCEDURE Exit ["comstime_host_exit"](status: INTEGER);
  PROCEDURE Restart* (entry: Proc);
  BEGIN Exit(1)
  END Restart;
END Coroutines.
