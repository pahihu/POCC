MODULE XmlRpcStatic;
  IMPORT Main, MainDebug, Out, UART, O := COberon, TCPNet, MI := ModuleInfo,
    HTTP, HTTPXmlRpc, RpcFirst;

  CONST Port = 49160; Sessions = 4;
  VAR descriptor: O.TaskDesc; stack: ARRAY 4096 * O.StackScale OF BYTE;

  PROCEDURE Run;
    VAR conn: TCPNet.Connection; catalog: MI.Module; i: INTEGER;
  BEGIN
    Out.Init(UART.PutCh);
    ASSERT(HTTPXmlRpc.Init(NIL));
    ASSERT(HTTPXmlRpc.Allow("first", "RpcFirst"));
    ASSERT(HTTPXmlRpc.Allow("alias", "RpcFirst"));
    ASSERT(HTTPXmlRpc.Allow("missing", "RpcMissing"));
    ASSERT(MI.Find("RpcFirst") # NIL);
    ASSERT(TCPNet.Init(5000) = TCPNet.OK);
    catalog := MI.root;
    FOR i := 1 TO Sessions DO
      ASSERT(TCPNet.Open("127.0.0.1", Port, 10000, conn) = TCPNet.OK);
      HTTP.Serve(conn);
      ASSERT(TCPNet.Close(conn, 5000) = TCPNet.OK);
      (*Remove the discovery list after the first request so subsequent
        calls must use the cached descriptor even under the other alias.*)
      IF i = 1 THEN MI.Publish(NIL) END
    END;
    MI.Publish(catalog);
    Out.String("XmlRpcStatic PASS"); Out.Ln; Main.Abort
  END Run;

BEGIN
  O.InstallLo(O.NewTask(descriptor, Run, 0, 0), stack); O.Loop
END XmlRpcStatic.
