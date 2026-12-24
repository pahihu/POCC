MODULE SysLogWire;
  (*Embedded RFC 5424 framing and the caller's bound ESP-AT UDP endpoint.*)
  IMPORT DateTime, UDPNet;

  CONST Reserve = 6; MaxApp = 48; MaxMessage = 768;

  PROCEDURE Append(VAR packet: ARRAY OF BYTE; VAR n: INTEGER; text: ARRAY OF CHAR);
    VAR i: INTEGER;
  BEGIN
    i := 0;
    WHILE text[i] # 0X DO packet[n] := ORD(text[i]); INC(n); INC(i) END
  END Append;

  PROCEDURE Digits(VAR packet: ARRAY OF BYTE; VAR n: INTEGER; value: INTEGER);
    VAR digits: ARRAY 5 OF BYTE; i: INTEGER;
  BEGIN
    i := 0;
    REPEAT digits[i] := ORD("0") + value MOD 10; INC(i); value := value DIV 10 UNTIL value = 0;
    WHILE i > 0 DO DEC(i); packet[n] := digits[i]; INC(n) END
  END Digits;

  PROCEDURE Clean(VAR packet: ARRAY OF BYTE; VAR n: INTEGER; text: ARRAY OF CHAR;
      limit: INTEGER; header: BOOLEAN);
    VAR i, b: INTEGER;
  BEGIN
    i := 0;
    WHILE (i < limit) & (text[i] # 0X) DO
      b := ORD(text[i]);
      IF header THEN
        IF (b < 33) OR (b > 126) THEN b := ORD("_") END
      ELSIF (b < 32) OR (b = 127) THEN b := ORD(" ")
      END;
      packet[n] := b; INC(n); INC(i)
    END;
    IF header & (i = 0) THEN packet[n] := ORD("-"); INC(n) END
  END Clean;

  PROCEDURE Format*(tcp: BOOLEAN; facility, severity: INTEGER;
      app, message: ARRAY OF CHAR; VAR packet: ARRAY OF BYTE): INTEGER;
    VAR stamp: ARRAY DateTime.ISOSize OF CHAR; start, size, n, i: INTEGER;
  BEGIN
    n := 0;
    IF (LEN(packet) >= Reserve + MaxApp + MaxMessage + 48) &
        (facility >= 0) & (facility <= 23) & (severity >= 0) & (severity <= 7) THEN
      start := 0; IF tcp THEN start := Reserve END;
      n := start; Append(packet, n, "<"); Digits(packet, n, facility*8+severity);
      Append(packet, n, ">1 ");
      IF DateTime.epochSet THEN DateTime.Now(stamp); Append(packet, n, stamp)
      ELSE Append(packet, n, "-")
      END;
      Append(packet, n, " - "); Clean(packet, n, app, MaxApp, TRUE);
      Append(packet, n, " - - - "); Clean(packet, n, message, MaxMessage, FALSE);
      IF tcp THEN
        size := n-start; n := 0; Digits(packet, n, size); Append(packet, n, " ");
        FOR i := 0 TO size-1 DO packet[n+i] := packet[start+i] END;
        INC(n, size)
      END
    END
    RETURN n
  END Format;

  PROCEDURE SendUDP*(host: ARRAY OF CHAR; port: INTEGER; packet: ARRAY OF BYTE; length, timeout: INTEGER): INTEGER;
  BEGIN RETURN UDPNet.SendTo(host, port, packet, length, timeout)
  END SendUDP;
END SysLogWire.
