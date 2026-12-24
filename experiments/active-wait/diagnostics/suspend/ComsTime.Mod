MODULE ComsTime;
  IMPORT Main, MainDebug, Oberon := COberon, Out := COut, Timers, Channels;

  VAR
    chanA, chanB, chanC, chanD: Channels.Channel;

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
    CONST runs = 2; repeat = 2000;
    VAR start, stop, sum: INTEGER;
      x, i, j, switches, pauses, ns, np: INTEGER;
  BEGIN sum := 0;
    FOR j := 1 TO runs DO
      start := Timers.Time(); switches := Oberon.NofLoops; pauses := Oberon.NofPauses;
      FOR i := 1 TO repeat DO
        x := Channels.ReceiveInt(chanD)
      END ;
      stop := Timers.Time(); ns := Oberon.NofLoops - switches; np := Oberon.NofPauses - pauses;
      Out.Int(stop - start, 8); Out.Ln;
      Out.String("Switches: "); Out.Int(ns, 0); Out.String(" Pauses: "); Out.Int(np, 0); Out.Ln;
      sum := sum + (stop - start)
    END ;
    Out.String("Average = ");
    stop := sum * 1000 DIV (repeat * runs);
    Out.Int(stop, 8);
    Out.String("us / iteration");
    Out.Ln;
    Out.String("Channel comm + Context Switch = ");
    Out.Int(stop DIV 4, 8);
    Out.String("us");
    Out.Ln;
    Oberon.After(1000 + Timers.Time());
    Main.Abort
  END Consume;

  PROCEDURE ComsTime;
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
    Oberon.Install(Oberon.NewTask( Prefix, 0,  0));
    Oberon.Install(Oberon.NewTask(  Delta, 0,  1));
    Oberon.Install(Oberon.NewTask(   Succ, 0,  2));
    Oberon.Install(Oberon.NewTask(Consume, 0, 99))
  END ComsTime;

BEGIN ComsTime;
  Out.Ln; Out.String("NofTasks="); Out.Int(Oberon.NofTasks, 0);
  Oberon.Loop
END ComsTime.
(* vim:set ts=2 sw=2 et: *)
