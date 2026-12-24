MODULE HostCoroAlignment;
  IMPORT SYSTEM, Main, O := COberon, Out, UART;

  VAR
    storage: RECORD
      word: INTEGER;
      guard: BYTE;
      stack: ARRAY 256 * O.StackScale OF BYTE
    END;
    desc: O.TaskDesc;

  PROCEDURE Task;
  BEGIN
    O.Pause;
    ASSERT(storage.guard = 5AH);
    Out.String("HostCoroAlignment PASS"); Out.Ln; Main.Abort
  END Task;

BEGIN
  Out.Init(UART.PutCh);
  ASSERT(SYSTEM.ADR(storage.stack) MOD 4 = 1);
  storage.guard := 5AH;
  O.InstallLo(O.NewTask(desc, Task, 0, 0), storage.stack);
  O.Loop
END HostCoroAlignment.
