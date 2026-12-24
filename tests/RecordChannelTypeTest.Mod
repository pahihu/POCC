MODULE RecordChannelTypeTest;
  IMPORT Main, MainDebug, O := COberon, C := Channels, Out, UART;

  TYPE
    Request = RECORD (C.Message) a, b: BOOLEAN END;
    Reply = RECORD (C.Message) a, b: BOOLEAN END;

  VAR
    ch: C.Channel;
    senderDesc, receiverDesc: O.TaskDesc;
    senderStack, receiverStack: ARRAY 512 OF BYTE;

  PROCEDURE Send;
    VAR request: Request;
  BEGIN
    request.a := TRUE; request.b := FALSE;
    C.SendMessage(ch, request);
    O.Stop
  END Send;

  PROCEDURE Receive;
    VAR reply: Reply;
  BEGIN
    C.ReceiveMessage(ch, reply);
    Out.String("RecordChannelTypeTest accepted a different record type"); Out.Ln;
    Main.Abort
  END Receive;

BEGIN
  Out.Init(UART.PutCh); C.Init(ch);
  O.InstallLo(O.NewTask(senderDesc, Send, 0, 0), senderStack);
  O.InstallLo(O.NewTask(receiverDesc, Receive, 0, 0), receiverStack);
  O.Loop
END RecordChannelTypeTest.
