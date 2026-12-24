MODULE ComsTime;
  IMPORT Main, MainDebug, Oberon := COberon, Out, Timers, Channels, RS232, RTC;

  VAR
    chanA, chanB, chanC, chanD: Channels.Channel;
    prefixStack, deltaStack, succStack, consumeStack: ARRAY 256 * Oberon.StackScale OF BYTE;
    prefixDesc, deltaDesc, succDesc, consumeDesc: Oberon.TaskDesc;


  PROCEDURE Prefix;
    VAR x: INTEGER;
  BEGIN
    Channels.SendInt(chanA, 0);
    REPEAT
      x := Channels.ReceiveInt(chanB);
      Channels.SendInt(chanA, x)
    UNTIL FALSE
  END Prefix;

  PROCEDURE Delta;
    VAR x: INTEGER;
  BEGIN
    REPEAT
      x := Channels.ReceiveInt(chanA);
      Channels.SendInt(chanC, x);
      Channels.SendInt(chanD, x);
    UNTIL FALSE
  END Delta;

  PROCEDURE Succ;
    VAR x: INTEGER;
  BEGIN
    REPEAT
      x := Channels.ReceiveInt(chanC);
      Channels.SendInt(chanB, x + 1)
    UNTIL FALSE
  END Succ;

  PROCEDURE Consume;
    CONST runs = 10; repeat = 20000; nsPerMs = 1000000;
    VAR start, stop, sum: INTEGER;
      x, i, j: INTEGER;
  BEGIN
    Out.String("Communication Time benchmark"); Out.Ln;
    Out.String("NofTasks="); Out.Int(Oberon.NofTasks, 0); Out.Ln;
    sum := 0;
    FOR j := 1 TO runs DO
      start := Timers.Time();
      FOR i := 1 TO repeat DO
        x := Channels.ReceiveInt(chanD)
      END ;
      stop := Timers.Time();
      Out.Int(stop - start, 8); Out.String(" ms"); Out.Ln;
      sum := sum + (stop - start)
    END ;
    Out.String("Average = ");
    (* The iteration count divides nsPerMs exactly. *)
    stop := sum * (nsPerMs DIV (repeat * runs));
    Out.Int(stop, 8);
    Out.String(" ns / iteration");
    Out.Ln;
    Out.String("Channel comm + Context Switch = ");
    Out.Int(stop DIV 4, 8);
    Out.String(" ns");
    Out.Ln;
    Oberon.After(1000 + Timers.Time());
    RS232.Flush; Main.Abort
  END Consume;

  PROCEDURE InstallTasks;
    (* Each round in the ring requires:
       4 channel comms + 4 process context switches.

       Results                    channel comm + ctx switch
       -------                    -------------------------
       INMOS T800 (20-25MHz)       700 -  900 ns    14-18 clks
       INMOS T414 (15-20MHz)      1000 - 1200 ns    14-18
       KRoC  occam-pi (x86 Linux)   15 -   40 ns
       JCSP  Pentium III/4        1500 - 5000 ns
       JVM / Go Channels            30 -  150 ns *)
  BEGIN
    Channels.Init(chanA);
    Channels.Init(chanB);
    Channels.Init(chanC);
    Channels.Init(chanD);
    Oberon.Install(Oberon.NewTask(prefixDesc, Prefix, 0, 0), prefixStack);
    Oberon.Install(Oberon.NewTask(deltaDesc, Delta, 0, 1), deltaStack);
    Oberon.Install(Oberon.NewTask(succDesc, Succ, 0, 2), succStack);
    Oberon.Install(Oberon.NewTask(consumeDesc, Consume, 0, 99), consumeStack)
  END InstallTasks;

BEGIN RTC.SetEpoch; Out.Init(RS232.PutCh); InstallTasks;
  Oberon.Loop
END ComsTime.
(* vim:set ts=2 sw=2 et: *)
