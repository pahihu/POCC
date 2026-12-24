MODULE TFTPClient;
  IMPORT O := COberon, UDPNet, T := TFTPTransfer;

  CONST ServerPort* = T.ServerPort; BlockSize* = T.BlockSize; DefaultTimeout* = T.DefaultTimeout;
    OK* = T.OK; Invalid* = T.Invalid; Busy* = T.Busy; TimedOut* = T.TimedOut;
    Network* = T.Network; RemoteError* = T.RemoteError; LocalIO* = T.LocalIO;

  TYPE Sink* = T.Sink; Source* = T.Source; Message* = T.Message;

  VAR networkResult*, remoteCode*: INTEGER;
    remoteMessage*: Message;

  PROCEDURE Begin(host: ARRAY OF CHAR; port: INTEGER; filename: ARRAY OF CHAR;
                  opcode, timeout: INTEGER; VAR length: INTEGER): INTEGER;
    VAR result, status: INTEGER;
  BEGIN
    result := Invalid;
    IF (O.CurTask # NIL) & (port > 0) & (port <= 65535) &
       (LEN(host) > 0) & (host[0] # 0X) & (timeout > 0) & (timeout <= 30000) THEN
      IF T.Claim() THEN
        length := T.Request(opcode, filename);
        IF length > 0 THEN
          networkResult := UDPNet.OK; remoteCode := 0; remoteMessage[0] := 0X;
          T.Reset; status := UDPNet.Init(timeout);
          IF status = UDPNet.OK THEN
            result := T.Bind(0, timeout); networkResult := T.networkResult
          ELSE result := Network; networkResult := status
          END
        END;
        IF result # OK THEN T.Release END
      ELSE result := Busy
      END
    END
    RETURN result
  END Begin;

  PROCEDURE Finish(timeout, result: INTEGER): INTEGER;
  BEGIN
    result := T.Close(timeout, result);
    networkResult := T.networkResult; remoteCode := T.remoteCode; remoteMessage := T.remoteMessage;
    T.Release
    RETURN result
  END Finish;

  PROCEDURE Get*(host: ARRAY OF CHAR; port: INTEGER; filename: ARRAY OF CHAR;
                 timeout: INTEGER; sink: Sink): INTEGER;
    VAR result, length: INTEGER;
  BEGIN
    result := Invalid;
    IF sink # NIL THEN result := Begin(host, port, filename, T.RRQ, timeout, length) END;
    IF result = OK THEN result := Finish(timeout, T.Get(host, port, length, timeout, sink)) END
    RETURN result
  END Get;

  PROCEDURE Put*(host: ARRAY OF CHAR; port: INTEGER; filename: ARRAY OF CHAR;
                 timeout: INTEGER; source: Source): INTEGER;
    VAR result, length: INTEGER;
  BEGIN
    result := Invalid;
    IF source # NIL THEN result := Begin(host, port, filename, T.WRQ, timeout, length) END;
    IF result = OK THEN result := Finish(timeout, T.Put(host, port, length, timeout, source)) END
    RETURN result
  END Put;

END TFTPClient.
