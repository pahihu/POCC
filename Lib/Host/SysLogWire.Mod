MODULE SysLogWire;
  IMPORT O := COberon, Timers, TCPNet;

  PROCEDURE Format* ["pocc_syslog_format"](tcp: BOOLEAN; facility, severity: INTEGER;
      app, message: ARRAY OF CHAR; VAR packet: ARRAY OF BYTE): INTEGER;
  PROCEDURE NativeSend ["pocc_syslog_udp"](host: ARRAY OF CHAR; port: INTEGER;
      packet: ARRAY OF BYTE; length: INTEGER): INTEGER;

  PROCEDURE SendUDP*(host: ARRAY OF CHAR; port: INTEGER; packet: ARRAY OF BYTE; length, timeout: INTEGER): INTEGER;
    VAR start, count, status: INTEGER;
  BEGIN
    start := Timers.Time();
    REPEAT
      count := NativeSend(host, port, packet, length);
      IF (count = 0) & (Timers.Time() - start < timeout) THEN
        IF O.CurTask = NIL THEN Timers.MSecDelay(1) ELSE O.Delay(1) END
      END
    UNTIL (count # 0) OR (Timers.Time() - start >= timeout);
    IF count > 0 THEN status := TCPNet.OK ELSIF count < 0 THEN status := TCPNet.ATError
    ELSE status := TCPNet.Timeout
    END
    RETURN status
  END SendUDP;
END SysLogWire.
