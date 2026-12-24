MODULE SysLogRemote;
  (*Plain RFC 5424 messages over UDP or octet-counted TCP.*)
  IMPORT TCPNet, Timers, SysLogWire;

  CONST UDP* = 1; TCP* = 2;
    OK* = TCPNet.OK; Invalid* = TCPNet.Invalid;
    Failed* = TCPNet.ATError; Timeout* = TCPNet.Timeout;

  PROCEDURE Send*(transport: INTEGER; host: ARRAY OF CHAR; port, timeout, facility, severity: INTEGER;
      app, message: ARRAY OF CHAR): INTEGER;
    VAR packet: ARRAY 1152 OF BYTE; length, status, start, left, count, closed: INTEGER;
      connection: TCPNet.Connection;
  BEGIN
    status := Invalid;
    IF ((transport = UDP) OR (transport = TCP)) & (port > 0) & (port <= 65535) & (timeout > 0) THEN
      length := SysLogWire.Format(transport = TCP, facility, severity, app, message, packet);
      IF length > 0 THEN
        start := Timers.Time();
        IF transport = UDP THEN
          status := SysLogWire.SendUDP(host, port, packet, length, timeout)
        ELSE
          status := TCPNet.Status();
          IF status # OK THEN status := TCPNet.Init(timeout) END;
          IF status = OK THEN status := TCPNet.Open(host, port, timeout, connection) END;
          IF status = OK THEN
            left := timeout - (Timers.Time() - start);
            IF left <= 0 THEN status := Timeout
            ELSE
              status := TCPNet.Send(connection, packet, length, left, count);
              IF (status = OK) & (count # length) THEN status := TCPNet.Protocol END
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
