MODULE HTTPInterop;
  IMPORT Main, MainDebug, O := COberon, Out, UART, TCPNet,
         HTTP, FlatDrive, FlatDir, SYSTEM, WatchDog, SDDrive;

  CONST Sessions = 17;
  VAR task: O.TaskDesc; stack: ARRAY 2048 OF BYTE;
    port: INTEGER;
    data: ARRAY 1500 OF BYTE;

  PROCEDURE MakeFile(name: ARRAY OF CHAR; count: INTEGER);
    VAR f: FlatDir.File; n: INTEGER;
  BEGIN
    FlatDir.Init(f); FlatDir.Create(f, name); ASSERT(f.open);
    n := FlatDir.Write(f, data, count); ASSERT(n = count);
    FlatDir.Close(f); ASSERT(~f.open)
  END MakeFile;

  PROCEDURE Command*;
    VAR value: ARRAY 64 OF CHAR;
  BEGIN
    ASSERT(HTTP.request.path = "/HTTPInterop/Command");
    ASSERT(HTTP.request.parameters = "lang=en");
    ASSERT(HTTP.Query("na+me", value) & (value = "matched value & x"));
    ASSERT(~HTTP.Query("missing", value) & (value = ""));
    ASSERT(HTTP.Query("empty", value) & (value = ""));
    HTTP.Reply("command")
  END Command;

  PROCEDURE WithArg*(n: INTEGER);
  BEGIN ASSERT(FALSE)
  END WithArg;

  PROCEDURE First;
  BEGIN HTTP.Reply("first")
  END First;

  PROCEDURE Second;
  BEGIN HTTP.Reply("second")
  END Second;

  PROCEDURE Run;
    VAR c: TCPNet.Connection; i: INTEGER;
  BEGIN
    Out.Init(UART.PutCh); WatchDog.Disable; SDDrive.Init;
    FlatDrive.Format(64); ASSERT(FlatDrive.res = FlatDrive.OK);
    FOR i := 0 TO LEN(data) - 1 DO data[i] := ORD("a") + i MOD 26 END;
    MakeFile("pub.index.html", LEN(data));
    MakeFile("private.txt", 1);
    data[0] := 128; MakeFile("pub.bad.txt", 1);
    MakeFile("pub.empty.txt", 0);
    ASSERT(HTTP.Register("/api", First));
    ASSERT(HTTP.Register("/api/test", Second));
    ASSERT(~HTTP.Register("invalid", Second));
    ASSERT(TCPNet.Init(5000) = TCPNet.OK);
    FOR i := 1 TO Sessions DO
      ASSERT(TCPNet.Open("localhost", port, 10000, c) = TCPNet.OK);
      HTTP.Serve(c);
      ASSERT(TCPNet.Close(c, 5000) = TCPNet.OK)
    END;
    Out.String("HTTPInterop PASS"); Out.Ln; Main.Abort
  END Run;

BEGIN
  SYSTEM.GET(-60, port);
  O.InstallLo(O.NewTask(task, Run, 0, 0), stack); O.Loop
END HTTPInterop.
