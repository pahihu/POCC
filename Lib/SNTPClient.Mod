MODULE SNTPClient;
  IMPORT O := COberon, Timers, UDPNet, DateTime, WatchDog;

  CONST
    ServerPort* = 123; DefaultTimeout* = 5000;
    OK* = 0; Invalid* = 1; Busy* = 2; TimedOut* = 3;
    Network* = 4; KissOfDeath* = 5; OutOfRange* = 6;
    HeaderSize = 48; Originate = 24; Transmit = 40;
    UnixAtRollover = 2085978496; (*2036-02-07T06:28:16Z*)
    UnixBiasLow = 61505152; (*2208988800 - 2^31*)
    MaxSeconds = 7FFFFFFFH;

  VAR
    busy: BOOLEAN;
    sequence: INTEGER;
    networkResult*: INTEGER;

  PROCEDURE GetWord(data: ARRAY OF BYTE; pos: INTEGER): INTEGER;
    VAR value, i: INTEGER;
  BEGIN
    value := data[pos]; IF value >= 128 THEN DEC(value, 256) END;
    FOR i := pos + 1 TO pos + 3 DO value := 256*value + data[i] END
    RETURN value
  END GetWord;

  PROCEDURE PutWord(VAR data: ARRAY OF BYTE; pos, value: INTEGER);
  BEGIN
    data[pos] := ROR(value, 24) MOD 256;
    data[pos + 1] := ROR(value, 16) MOD 256;
    data[pos + 2] := ROR(value, 8) MOD 256;
    data[pos + 3] := value MOD 256
  END PutWord;

  PROCEDURE SameHost(source: UDPNet.Host; host: ARRAY OF CHAR): BOOLEAN;
    VAR i: INTEGER;
  BEGIN
    i := 0;
    WHILE (i < LEN(host)) & (source[i] # 0X) & (source[i] = host[i]) DO INC(i) END
    RETURN (source[i] = 0X) & ((i = LEN(host)) OR (host[i] = 0X))
  END SameHost;

  PROCEDURE Decode(data: ARRAY OF BYTE; VAR unixSeconds: INTEGER): INTEGER;
    VAR ntp, result: INTEGER;
  BEGIN
    ntp := GetWord(data, Transmit); result := OutOfRange;
    (*Interpret the wire seconds in the window from 1970 through January 2038.
      The sign bit selects the two sides of the February 2036 NTP rollover.*)
    IF ntp < 0 THEN
      ntp := ntp - (-MaxSeconds - 1);
      IF ntp >= UnixBiasLow THEN unixSeconds := ntp - UnixBiasLow; result := OK END
    ELSIF ntp <= MaxSeconds - UnixAtRollover THEN
      unixSeconds := UnixAtRollover + ntp; result := OK
    END
    RETURN result
  END Decode;

  PROCEDURE Query*(host: ARRAY OF CHAR; port, timeout: INTEGER;
                   VAR unixSeconds: INTEGER): INTEGER;
    VAR packet: ARRAY HeaderSize OF BYTE; source: UDPNet.Host;
      deadline, tick, i, sourcePort, length, version, result, status: INTEGER;
  BEGIN
    result := Invalid;
    IF (O.CurTask # NIL) & (port > 0) & (port <= 65535) &
       (timeout > 0) & (timeout <= 30000) THEN
      IF busy THEN result := Busy
      ELSE
        busy := TRUE; deadline := Timers.Time() + timeout; tick := Timers.UTime();
        IF sequence = MaxSeconds THEN sequence := 0 END;
        INC(sequence);
        FOR i := 0 TO HeaderSize - 1 DO packet[i] := 0 END;
        packet[0] := 23H; (*NTPv4 client*)
        PutWord(packet, Transmit, tick);
        PutWord(packet, Transmit + 4, sequence);
        networkResult := UDPNet.SendTo(host, port, packet, HeaderSize, timeout);
        IF networkResult = UDPNet.Invalid THEN result := Invalid
        ELSIF networkResult # UDPNet.OK THEN result := Network
        ELSE
          result := TimedOut;
          WHILE (result = TimedOut) & (Timers.Time() - deadline < 0) DO
            status := UDPNet.ReceiveFrom(packet, source, sourcePort, length);
            IF status = UDPNet.WouldBlock THEN O.Delay(1)
            ELSIF (status = UDPNet.OK) OR (status = UDPNet.Truncated) THEN
              IF (length = HeaderSize) & (sourcePort = port) & SameHost(source, host) &
                 (GetWord(packet, Originate) = tick) &
                 (GetWord(packet, Originate + 4) = sequence) THEN
                version := packet[0] DIV 8 MOD 8;
                IF (packet[0] MOD 8 = 4) & ((version = 3) OR (version = 4)) THEN
                  IF packet[1] = 0 THEN result := KissOfDeath
                  ELSIF (packet[0] < 0C0H) & (packet[1] <= 15) &
                        ((GetWord(packet, Transmit) # 0) OR
                         (GetWord(packet, Transmit + 4) # 0)) THEN
                    result := Decode(packet, unixSeconds)
                  END
                END
              END
            ELSE networkResult := status; result := Network
            END
          END
        END;
        busy := FALSE
      END
    END
    RETURN result
  END Query;

  PROCEDURE Sync*(host: ARRAY OF CHAR; port, timeout: INTEGER): INTEGER;
    VAR seconds, result: INTEGER;
  BEGIN
    result := Query(host, port, timeout, seconds);
    IF result = OK THEN
      DateTime.SetEpoch(1970, 1, 1, 0, 0, 0);
      WatchDog.SetSeconds(seconds)
    END
    RETURN result
  END Sync;

BEGIN busy := FALSE; sequence := 0; networkResult := UDPNet.OK
END SNTPClient.
