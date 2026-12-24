MODULE SysLogRemote;
  (*Plain RFC 5424 messages over UDP or octet-counted TCP.*)
  IMPORT O := COberon, TCPNet, Timers;

  CONST UDP* = 1; TCP* = 2;
    OK* = TCPNet.OK; Invalid* = TCPNet.Invalid;
    Failed* = TCPNet.ATError; Timeout* = TCPNet.Timeout;

  PROCEDURE Format ["pocc_syslog_format"](tcp: BOOLEAN; facility, severity: INTEGER;
      app, message: ARRAY OF CHAR; VAR packet: ARRAY OF BYTE): INTEGER;
  PROCEDURE SendDatagram ["pocc_syslog_udp"](host: ARRAY OF CHAR; port: INTEGER;
      packet: ARRAY OF BYTE; length: INTEGER): INTEGER;

  PROCEDURE Send*(transport: INTEGER; host: ARRAY OF CHAR; port, timeout, facility, severity: INTEGER;
      app, message: ARRAY OF CHAR): INTEGER;
    VAR packet: ARRAY 1152 OF BYTE; length, status, start, left, count, closed: INTEGER;
      connection: TCPNet.Connection;
  BEGIN
    status := Invalid;
    IF ((transport = UDP) OR (transport = TCP)) & (port > 0) & (port <= 65535) & (timeout > 0) THEN
      length := Format(transport = TCP, facility, severity, app, message, packet);
      IF length > 0 THEN
        start := Timers.Time();
        IF transport = UDP THEN
          REPEAT
            count := SendDatagram(host, port, packet, length);
            IF (count = 0) & (Timers.Time() - start < timeout) THEN
              IF O.CurTask = NIL THEN Timers.MSecDelay(1) ELSE O.Delay(1) END
            END
          UNTIL (count # 0) OR (Timers.Time() - start >= timeout);
          IF count > 0 THEN status := OK ELSIF count < 0 THEN status := Failed
          ELSE status := Timeout
          END
        ELSE
          status := TCPNet.Status();
          IF status # OK THEN status := TCPNet.Init(timeout) END;
          IF status = OK THEN status := TCPNet.Open(host, port, timeout, connection) END;
          IF status = OK THEN
            left := timeout - (Timers.Time() - start);
            IF left <= 0 THEN status := Timeout
            ELSE status := TCPNet.Send(connection, packet, length, left, count)
            END;
            closed := TCPNet.Close(connection, timeout);
            IF status = OK THEN status := closed END
          END
        END
      END
    END
    RETURN status
  END Send;
END SysLogRemote.
