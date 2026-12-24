MODULE WebSocketInterop;
  IMPORT Main, MainDebug, Out, UART, O := COberon, TCPNet, HTTP, WebSocket, SYSTEM;

  CONST Sessions = 15;
  VAR descriptor: O.TaskDesc; stack: ARRAY 2048 OF BYTE; port: INTEGER;

  PROCEDURE Echo(opcode, length: INTEGER; VAR payload: ARRAY OF BYTE);
  BEGIN ASSERT(WebSocket.Send(opcode, payload, length))
  END Echo;

  PROCEDURE Status;
  BEGIN HTTP.Reply("ready")
  END Status;

  PROCEDURE Run;
    VAR c: TCPNet.Connection; i: INTEGER;
  BEGIN
    Out.Init(UART.PutCh); WebSocket.Register(Echo);
    ASSERT(HTTP.Register("/health", Status));
    ASSERT(TCPNet.Init(5000) = TCPNet.OK);
    FOR i := 1 TO Sessions DO
      ASSERT(TCPNet.Open("localhost", port, 10000, c) = TCPNet.OK);
      HTTP.Serve(c);
      ASSERT(TCPNet.Close(c, 5000) = TCPNet.OK)
    END;
    Out.String("WebSocketInterop PASS"); Out.Ln; Main.Abort
  END Run;

BEGIN
  SYSTEM.GET(-60, port);
  O.InstallLo(O.NewTask(descriptor, Run, 0, 0), stack); O.Loop
END WebSocketInterop.
