MODULE XmlRpcInterop;
  IMPORT Main, MainDebug, Out, UART, O := COberon, TCPNet, HTTP, HTTPXmlRpc, HTTPPost,
    Modules, FlatDrive, Storage, SYSTEM;

  VAR descriptor: O.TaskDesc; stack: ARRAY 3584 OF BYTE;
    port, sessions: INTEGER;

  PROCEDURE Health;
  BEGIN
    ASSERT(HTTPPost.contentLength = 4);
    ASSERT(HTTPPost.bodyFile[0] # 0X);
    HTTP.Reply("ready")
  END Health;

  PROCEDURE Load(name: ARRAY OF CHAR; VAR module: Modules.Module);
  BEGIN Modules.Load(name, module)
  END Load;

  PROCEDURE Run;
    VAR conn: TCPNet.Connection; i: INTEGER;
  BEGIN
    Out.Init(UART.PutCh);
    FlatDrive.Mount; ASSERT(FlatDrive.mounted);
    HTTP.SetCommands(FALSE); HTTPPost.Register(8);
    ASSERT(HTTP.Register("/health", Health));
    ASSERT(HTTPXmlRpc.Init(Load));
    ASSERT(HTTPXmlRpc.Allow("examples", "RpcMissing"));
    ASSERT(HTTPXmlRpc.Allow("examples", "RpcFirst"));
    ASSERT(HTTPXmlRpc.Allow("examples", "RpcEcho"));
    ASSERT(Modules.Find("RpcFirst") = NIL);
    ASSERT(Modules.Find("RpcEcho") = NIL);
    ASSERT(TCPNet.Init(5000) = TCPNet.OK);
    FOR i := 1 TO sessions DO
      ASSERT(TCPNet.Open("localhost", port, 10000, conn) = TCPNet.OK);
      HTTP.Serve(conn);
      ASSERT(TCPNet.Close(conn, 5000) = TCPNet.OK);
      IF i = 1 THEN ASSERT(Modules.Find("RpcEcho") = NIL) END;
      IF i = 2 THEN
        ASSERT(Modules.Find("RpcFirst") # NIL); ASSERT(Modules.Find("RpcEcho") = NIL)
      END
    END;
    ASSERT(Modules.Find("RpcEcho") # NIL); ASSERT(Modules.Find("RpcHidden") = NIL);
    ASSERT(~HTTPXmlRpc.active & (HTTPXmlRpc.paramCount = 0) & (HTTPXmlRpc.methodName[0] = 0X));
    Out.String("XmlRpcInterop PASS"); Out.Ln; Main.Abort
  END Run;

BEGIN
  SYSTEM.GET(-60, port); sessions := port DIV 10000H; port := port MOD 10000H;
  Storage.SetStackReserve(4096);
  O.InstallLo(O.NewTask(descriptor, Run, 0, 0), stack); O.Loop
END XmlRpcInterop.
