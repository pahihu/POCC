MODULE HeapGCTest;
  IMPORT Main, MainDebug, Storage, O := COberon, WatchDog, Out, UART, SYSTEM;
  TYPE Link = POINTER TO RECORD next: Link; value: INTEGER END;
    Large = POINTER TO RECORD data: ARRAY 6000 OF BYTE END;
  VAR root: Link; area: Large; baseline, n: INTEGER;
    taskA, taskB: O.TaskDesc;
    stackA, stackB: ARRAY 768 OF BYTE;
    suspended, passed: BOOLEAN;
  
  PROCEDURE Build;
    VAR child: Link;
  BEGIN
    NEW(root); NEW(child); ASSERT((root # NIL) & (child # NIL));
    root.value := 123; child.value := 456;
    root.next := child; child.next := root
  END Build;

  PROCEDURE CheckInterior(VAR value: INTEGER);
  BEGIN root := NIL; Storage.Collect; ASSERT(value = 123)
  END CheckInterior;

  PROCEDURE DropRoot;
  BEGIN CheckInterior(root.value)
  END DropRoot;

  PROCEDURE Churn;
    VAR i: INTEGER; p: Large;
  BEGIN
    FOR i := 0 TO 20 DO
      NEW(p); ASSERT(p # NIL); p.data[0] := 99; p := NIL
    END
  END Churn;

  PROCEDURE Sleeper;
    VAR local: Link;
  BEGIN
    NEW(local); ASSERT(local # NIL); local.value := 923;
    suspended := TRUE; O.Stop;
    ASSERT(local.value = 923); passed := TRUE;
    O.Stop
  END Sleeper;

  PROCEDURE Collector;
  BEGIN
    ASSERT(suspended); Storage.Collect;
    NEW(area); ASSERT(area # NIL); area.data[0] := 15;
    O.Wake(SYSTEM.VAL(O.Task, SYSTEM.ADR(taskA)));
    O.Pause;
    ASSERT(passed);
    Out.String("HeapGCTest PASS"); Out.Ln; Main.Abort
  END Collector;

BEGIN
  WatchDog.Disable; Out.Init(UART.PutCh);
  IF SYSTEM.BIT(-60, 0) THEN Storage.ReserveBelowStack(16384) END;
  ASSERT(Storage.heapLim - Storage.heapOrg > 12064);
  baseline := Storage.allocated; Build; Storage.Collect;
  ASSERT(root.next.value = 456); ASSERT(Storage.allocated >= baseline + 64);
  DropRoot; Churn; Storage.Collect;
  ASSERT(Storage.allocated < baseline + 6000);
  NEW(area); ASSERT(area # NIL); n := Storage.allocated;
  DISPOSE(area); ASSERT((area = NIL) & (Storage.allocated < n));
  suspended := FALSE; passed := FALSE;
  O.InstallHi(O.NewTask(taskA, Sleeper, 0, 0), stackA);
  O.InstallLo(O.NewTask(taskB, Collector, 0, 0), stackB);
  O.Loop
END HeapGCTest.
