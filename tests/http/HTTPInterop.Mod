MODULE HTTPInterop;
  IMPORT Main, MainDebug, O := COberon, Out, UART, TCPNet,
         FlatDrive, FlatDir, HTTP, HTTPServeFiles, HTTPPost, SYSTEM, WatchDog, SDDrive;

  CONST Sessions = 34;
  VAR task: O.TaskDesc; stack: ARRAY 2048 OF BYTE;
    port, posts: INTEGER;
    posted: FlatDir.Name;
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

  PROCEDURE Upload*;
    VAR f: FlatDir.File; count, i, off, left: INTEGER;
  BEGIN
    ASSERT(HTTP.request.post & (HTTPPost.bodyFile # ""));
    posted := HTTPPost.bodyFile; FlatDir.OpenExact(f, posted);
    ASSERT(FlatDrive.res = FlatDrive.OK);
    ASSERT(f.size = HTTPPost.contentLength);
    off := 0;
    WHILE off < f.size DO
      left := f.size - off;
      IF left > LEN(data) THEN left := LEN(data) END;
      count := FlatDir.Read(f, data, left);
      ASSERT((FlatDrive.res = FlatDrive.OK) & (count = left));
      FOR i := 0 TO count - 1 DO ASSERT(data[i] = (i + off) MOD 128) END;
      INC(off, count); O.Pause
    END;
    FlatDir.Close(f); ASSERT(~f.open);
    INC(posts); HTTP.Reply("uploaded")
  END Upload;

  PROCEDURE Run;
    VAR c: TCPNet.Connection; i: INTEGER; f: FlatDir.File;
  BEGIN
    posts := 0; Out.Init(UART.PutCh); WatchDog.Disable; SDDrive.Init;
    FlatDrive.Format(64); ASSERT(FlatDrive.res = FlatDrive.OK);
    FOR i := 0 TO LEN(data) - 1 DO data[i] := ORD("a") + i MOD 26 END;
    MakeFile("pub.index.html", LEN(data));
    MakeFile("private.txt", 1);
    data[0] := 128; MakeFile("pub.bad.txt", 1);
    MakeFile("pub.empty.txt", 0);
    MakeFile("httpbody.00000000", 1);
    HTTPServeFiles.Register(NIL);
    HTTPPost.Register(HTTPPost.DefaultBodyLimit);
    ASSERT(HTTPPost.bodyLimit = 12 * 1024);
    HTTPPost.SetBodyLimit(-1); ASSERT(HTTPPost.bodyLimit = 12 * 1024);
    ASSERT(HTTP.Register("/upload", Upload));
    ASSERT(HTTP.Register("/api", First));
    ASSERT(HTTP.Register("/api/test", Second));
    ASSERT(~HTTP.Register("invalid", Second));
    ASSERT(TCPNet.Init(5000) = TCPNet.OK);
    FOR i := 1 TO Sessions DO
      IF i = Sessions - 2 THEN HTTPPost.SetBodyLimit(3) END;
      IF i = Sessions THEN
        FlatDir.OpenExact(f, "httpbody.00000000"); ASSERT(f.open & (f.size = 1)); FlatDir.Close(f);
        FlatDir.OpenExact(f, "httpbody.00000004"); ASSERT(FlatDrive.res = FlatDrive.NotFound);
        FlatDir.OpenExact(f, "httpbody.00000005"); ASSERT(FlatDrive.res = FlatDrive.NotFound);
        FlatDrive.Format(3); ASSERT(FlatDrive.res = FlatDrive.OK)
      END;
      ASSERT(TCPNet.Open("localhost", port, 10000, c) = TCPNet.OK);
      posted[0] := 0X; HTTP.Serve(c);
      IF posted # "" THEN
        FlatDir.OpenExact(f, posted); ASSERT(FlatDrive.res = FlatDrive.NotFound)
      END;
      ASSERT(TCPNet.Close(c, 5000) = TCPNet.OK)
    END;
    ASSERT(posts = 4);
    FlatDir.OpenExact(f, "httpbody.00000007"); ASSERT(FlatDrive.res = FlatDrive.NotFound);
    ASSERT(FlatDrive.Allocate() = 2);
    Out.String("HTTPInterop PASS"); Out.Ln; Main.Abort
  END Run;

BEGIN
  SYSTEM.GET(-60, port);
  O.InstallLo(O.NewTask(task, Run, 0, 0), stack); O.Loop
END HTTPInterop.
