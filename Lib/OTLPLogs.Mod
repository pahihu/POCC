MODULE OTLPLogs;
  IMPORT O := OTLPJSON;

  CONST DefaultPort* = O.DefaultPort; MaxMessage* = 768;
    OK* = O.OK; Partial* = O.Partial; Retry* = O.Retry; Rejected* = O.Rejected;
    Invalid* = O.Invalid; BadResponse* = O.BadResponse;

  TYPE
    Record* = RECORD
      level*: INTEGER;
      message*: ARRAY MaxMessage+1 OF CHAR;
      timestamp: O.Timestamp
    END;
    Reply* = O.Reply;
    Endpoint* = RECORD
      host: ARRAY 254 OF CHAR;
      port, timeout: INTEGER
    END;

  PROCEDURE Capture*(VAR item: Record; level: INTEGER; message: ARRAY OF CHAR; timestamp: BOOLEAN);
    VAR i: INTEGER;
  BEGIN
    item.level := level; i := 0;
    WHILE (i < MaxMessage) & (message[i] # 0X) DO
      item.message[i] := message[i]; INC(i)
    END;
    item.message[i] := 0X; item.timestamp[0] := 0X;
    IF timestamp THEN O.Now(item.timestamp) END
  END Capture;

  PROCEDURE ValidHost*(host: ARRAY OF CHAR): BOOLEAN;
  BEGIN RETURN O.ValidHost(host)
  END ValidHost;

  PROCEDURE SetEndpoint*(VAR endpoint: Endpoint; host: ARRAY OF CHAR; port, timeout: INTEGER): BOOLEAN;
    VAR i: INTEGER; ok: BOOLEAN;
  BEGIN
    ok := ValidHost(host) & (port > 0) & (port <= 65535) & (timeout > 0);
    endpoint.port := 0;
    IF ok THEN
      i := 0;
      WHILE host[i] # 0X DO endpoint.host[i] := host[i]; INC(i) END;
      endpoint.host[i] := 0X; endpoint.port := port; endpoint.timeout := timeout
    END
    RETURN ok
  END SetEndpoint;

  PROCEDURE Severity(level: INTEGER): INTEGER;
    VAR value: INTEGER;
  BEGIN
    value := 0;
    IF (level >= 0) & (level <= 2) THEN value := 24-level
    ELSIF level = 3 THEN value := 17
    ELSIF level = 4 THEN value := 13
    ELSIF level = 5 THEN value := 10
    ELSIF level = 6 THEN value := 9
    ELSIF level = 7 THEN value := 5
    END
    RETURN value
  END Severity;

  PROCEDURE Encode(VAR buf: O.Payload; VAR n: INTEGER; item: Record);
    VAR level: INTEGER;
  BEGIN
    O.Put(buf, n, "{");
    IF item.timestamp[0] # 0X THEN
      O.Key(buf, n, "timeUnixNano"); O.Quoted(buf, n, item.timestamp); O.Put(buf, n, ",")
    END;
    O.Key(buf, n, "severityNumber"); level := Severity(item.level);
    IF level >= 10 THEN O.Put(buf, n, CHR(ORD("0")+level DIV 10)) END;
    O.Put(buf, n, CHR(ORD("0")+level MOD 10)); O.Put(buf, n, ",");
    O.Key(buf, n, "body"); O.Put(buf, n, "{");
    O.Key(buf, n, "stringValue"); O.Quoted(buf, n, item.message); O.Text(buf, n, "}}")
  END Encode;

  PROCEDURE Batch(VAR buf: O.Payload; VAR records: ARRAY OF Record;
      first, count: INTEGER; service: ARRAY OF CHAR; VAR used: INTEGER): INTEGER;
    VAR n, before: INTEGER; fit: BOOLEAN;
  BEGIN
    n := 0; used := 0; fit := TRUE;
    O.Envelope(buf, n, "resourceLogs", "scopeLogs", "logRecords", service);
    WHILE fit & (used < count) DO
      before := n;
      IF used > 0 THEN O.Put(buf, n, ",") END;
      Encode(buf, n, records[(first+used) MOD LEN(records)]);
      fit := (n >= 0) & (n <= O.PayloadSize-O.EnvelopeEndSize);
      IF fit THEN INC(used) ELSE n := before END
    END;
    O.Finish(buf, n)
    RETURN n
  END Batch;

  PROCEDURE Send*(endpoint: Endpoint; service: ARRAY OF CHAR;
      VAR records: ARRAY OF Record; first, count: INTEGER; VAR used: INTEGER; VAR info: Reply): INTEGER;
    VAR payload: O.Payload; length, status: INTEGER;
  BEGIN
    CLEAR(info); status := Invalid; used := 0;
    IF (endpoint.port > 0) &
        (first >= 0) & (first < LEN(records)) & (count > 0) & (count <= LEN(records)) THEN
      length := Batch(payload, records, first, count, service, used);
      IF (length > 0) & (used > 0) THEN
        status := O.Exchange(endpoint.host, endpoint.port, endpoint.timeout, O.Logs, payload, length, info)
      END
    END
    RETURN status
  END Send;
END OTLPLogs.
