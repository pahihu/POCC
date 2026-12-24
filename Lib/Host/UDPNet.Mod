MODULE UDPNet;
  IMPORT O := COberon, Timers;
  CONST
    OK* = 0; Invalid* = 1; NotReady* = 2; Busy* = 4; Timeout* = 5;
    ATError* = 6; Closed* = 7; Protocol* = 9; Disconnected* = 10;
    WouldBlock* = 11; Truncated* = 12; MaxDatagram* = 1460; QueueSize* = 2;
  TYPE Host* = ARRAY 16 OF CHAR;
  VAR dropped*: INTEGER;
    ready, bound, sending: BOOLEAN;

  PROCEDURE NativeInit ["host_net_init"](): BOOLEAN;
  PROCEDURE NativeBind ["host_udp_bind"](port: INTEGER): BOOLEAN;
  PROCEDURE NativeClose ["host_udp_close"];
  PROCEDURE NativeSend ["host_udp_send"](host: ARRAY OF CHAR; port: INTEGER; data: ARRAY OF BYTE; length: INTEGER): INTEGER;
  PROCEDURE NativeRead ["host_udp_read"](VAR data: ARRAY OF BYTE; VAR host: Host; VAR port, length: INTEGER): INTEGER;

  PROCEDURE Init*(timeout: INTEGER): INTEGER;
    VAR result: INTEGER;
  BEGIN result := Invalid;
    IF timeout > 0 THEN
      ready := NativeInit();
      IF ready THEN result := OK ELSE result := Disconnected END
    END
    RETURN result
  END Init;

  PROCEDURE Join*(ssid, password: ARRAY OF CHAR; timeout: INTEGER): INTEGER;
    VAR result: INTEGER;
  BEGIN
    IF timeout <= 0 THEN result := Invalid ELSIF ~ready THEN result := NotReady
    ELSIF bound THEN result := Busy ELSE result := OK END
    RETURN result
  END Join;

  PROCEDURE Bind*(port, timeout: INTEGER): INTEGER;
    VAR result: INTEGER;
  BEGIN
    IF (port < 1) OR (port > 65535) OR (timeout <= 0) THEN result := Invalid
    ELSIF ~ready THEN result := NotReady ELSIF bound THEN result := Busy
    ELSE bound := NativeBind(port); IF bound THEN result := OK ELSE result := ATError END
    END
    RETURN result
  END Bind;

  PROCEDURE Close*(timeout: INTEGER): INTEGER;
    VAR result: INTEGER;
  BEGIN
    IF timeout <= 0 THEN result := Invalid ELSIF sending THEN result := Busy
    ELSIF ~bound THEN result := Closed
    ELSE NativeClose; bound := FALSE; result := OK END
    RETURN result
  END Close;

  PROCEDURE TerminatedHost(host: ARRAY OF CHAR): BOOLEAN;
    VAR i: INTEGER;
  BEGIN
    i := 0;
    WHILE (i < LEN(host)) & (host[i] # 0X) DO INC(i) END
    RETURN (i > 0) & (i < LEN(host))
  END TerminatedHost;

  PROCEDURE SendTo*(host: ARRAY OF CHAR; port: INTEGER; data: ARRAY OF BYTE; length, timeout: INTEGER): INTEGER;
    VAR n, start, result: INTEGER;
  BEGIN
    IF (port < 1) OR (port > 65535) OR (length < 1) OR (length > LEN(data)) OR
       (length > MaxDatagram) OR (timeout <= 0) OR ~TerminatedHost(host) THEN result := Invalid
    ELSIF ~bound THEN result := Closed ELSIF sending THEN result := Busy
    ELSE
      sending := TRUE; start := Timers.Time();
      REPEAT
        n := NativeSend(host, port, data, length);
        IF (n = 0) & (Timers.Time() - start < timeout) THEN
          IF O.CurTask = NIL THEN Timers.MSecDelay(1) ELSE O.Delay(1) END
        END
      UNTIL (n # 0) OR (Timers.Time() - start >= timeout);
      sending := FALSE;
      IF n > 0 THEN result := OK ELSIF n < 0 THEN result := ATError ELSE result := Timeout END
    END
    RETURN result
  END SendTo;

  PROCEDURE ReceiveFrom*(VAR data: ARRAY OF BYTE; VAR host: Host; VAR port, length: INTEGER): INTEGER;
    VAR result: INTEGER;
  BEGIN port := 0; length := 0; host[0] := 0X;
    IF ~bound THEN result := Closed ELSE result := NativeRead(data, host, port, length) END
    RETURN result
  END ReceiveFrom;

  PROCEDURE Recover*(timeout: INTEGER): INTEGER;
    VAR result: INTEGER;
  BEGIN
    IF timeout <= 0 THEN result := Invalid ELSIF sending THEN result := Busy
    ELSE
      IF bound THEN NativeClose; bound := FALSE END;
      result := Init(timeout)
    END
    RETURN result
  END Recover;
END UDPNet.
