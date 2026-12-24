MODULE TCPNetExample;
  IMPORT O := COberon, TCPNet;
  TYPE Buffer* = ARRAY 512 OF BYTE;
  VAR task: O.Task;
    taskStack: ARRAY 576 * O.StackScale OF BYTE;
    taskDesc: O.TaskDesc;
    result*, received*: INTEGER;
    reply*: Buffer;
    request: ARRAY 5 OF BYTE;

  PROCEDURE Client;
    VAR c: TCPNet.Connection;
      n, status: INTEGER;
  BEGIN
    result := TCPNet.Init(5000);
    IF result = TCPNet.OK THEN result := TCPNet.Join("YOUR_SSID", "YOUR_PASSWORD", 30000) END;
    IF result = TCPNet.OK THEN
      result := TCPNet.Open("192.168.1.10", 7, 15000, c);
      IF result = TCPNet.OK THEN
        request[0] := 104; request[1] := 101; request[2] := 108;
        request[3] := 108; request[4] := 111;
        result := TCPNet.Send(c, request, LEN(request), 10000, n);
        IF result = TCPNet.OK THEN
          result := TCPNet.Receive(c, reply, LEN(reply), 10000, received)
        END;
        status := TCPNet.Close(c, 5000);
        IF result = TCPNet.OK THEN result := status END
      END
    END;
    O.Stop
  END Client;

  PROCEDURE Start*;
  BEGIN
    IF task = NIL THEN task := O.NewTask(taskDesc, Client, 0, 0); O.InstallLo(task, taskStack) END
  END Start;
BEGIN task := NIL; received := 0; result := TCPNet.NotReady
END TCPNetExample.
