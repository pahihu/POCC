MODULE DBFWebInterop;
  IMPORT Main, UART, O := COberon, FlatDrive, TCPNet, HTTP, HTTPServeFiles, HTTPPost, DBFWeb, SYSTEM;

  CONST Sessions = 18; Guard = 13579BDFH;
  VAR descriptor: O.TaskDesc; stack: ARRAY 1664 OF BYTE; port: INTEGER;

  PROCEDURE Run;
    VAR c: TCPNet.Connection; i, guard: INTEGER;
  BEGIN
    FlatDrive.Mount; ASSERT(FlatDrive.mounted);
    ASSERT(DBFWeb.Register());
    HTTPServeFiles.Register(DBFWeb.StaticFile);
    HTTPPost.Register(HTTPPost.DefaultBodyLimit);
    ASSERT(TCPNet.Init(5000) = TCPNet.OK);
    FOR i := 1 TO Sessions DO
      ASSERT(TCPNet.Open("localhost", port, 10000, c) = TCPNet.OK);
      HTTP.Serve(c);
      ASSERT(TCPNet.Close(c, 5000) = TCPNet.OK)
    END;
    SYSTEM.GET(SYSTEM.ADR(stack), guard); ASSERT(guard = Guard);
    UART.PutCh("O"); UART.PutCh("K"); UART.PutCh(0AX); Main.Abort
  END Run;

BEGIN
  SYSTEM.GET(-60, port);
  SYSTEM.PUT(SYSTEM.ADR(stack), Guard);
  O.InstallLo(O.NewTask(descriptor, Run, 0, 0), stack); O.Loop
END DBFWebInterop.
