MODULE OTLPLogs;
  IMPORT TCPNet, OTLPHTTP, SysLog, UTF8, J := JSON, P := JSONParser, StringRiders;

  CONST DefaultPort* = 4318;
    OK* = 0; Partial* = 1; Retry* = 2; Rejected* = 3; Invalid* = 4; BadResponse* = 5;
    PayloadSize = 8192; ResponseSize = 1024;

  TYPE
    Record* = RECORD
      level*: INTEGER;
      message*: ARRAY SysLog.MaxMessage+1 OF CHAR;
      timestamp: ARRAY 24 OF CHAR
    END;
    Reply* = RECORD
      httpStatus*, netStatus*, retryAfter*, rejected*: INTEGER
    END;
    Payload = ARRAY PayloadSize+1 OF CHAR;

  PROCEDURE Now ["pocc_host_unix_nanos"](VAR text: ARRAY OF CHAR);

  PROCEDURE Capture*(VAR item: Record; level: INTEGER; message: ARRAY OF CHAR; timestamp: BOOLEAN);
    VAR i: INTEGER;
  BEGIN
    item.level := level; i := 0;
    WHILE (i < SysLog.MaxMessage) & (message[i] # 0X) DO
      item.message[i] := message[i]; INC(i)
    END;
    item.message[i] := 0X; item.timestamp[0] := 0X;
    IF timestamp THEN Now(item.timestamp) END
  END Capture;

  PROCEDURE ValidHost*(host: ARRAY OF CHAR): BOOLEAN;
    VAR i: INTEGER; ch: CHAR; ok: BOOLEAN;
  BEGIN
    i := 0; ok := TRUE;
    WHILE ok & (i < 253) & (host[i] # 0X) DO
      ch := host[i];
      ok := (ch >= "A") & (ch <= "Z") OR (ch >= "a") & (ch <= "z") OR
            (ch >= "0") & (ch <= "9") OR (ch = ".") OR (ch = "-");
      INC(i)
    END
    RETURN ok & (i > 0) & (host[i] = 0X)
  END ValidHost;

  PROCEDURE Put(VAR buf: Payload; VAR n: INTEGER; ch: CHAR);
  BEGIN
    IF n >= 0 THEN
      IF n < PayloadSize THEN buf[n] := ch; INC(n) ELSE n := -1 END
    END
  END Put;

  PROCEDURE Text(VAR buf: Payload; VAR n: INTEGER; s: ARRAY OF CHAR);
    VAR i: INTEGER;
  BEGIN
    i := 0;
    WHILE (n >= 0) & (s[i] # 0X) DO Put(buf, n, s[i]); INC(i) END
  END Text;

  PROCEDURE Hex(digit: INTEGER): CHAR;
  BEGIN
    IF digit < 10 THEN digit := digit + ORD("0") ELSE digit := digit - 10 + ORD("A") END
    RETURN CHR(digit)
  END Hex;

  PROCEDURE Quoted(VAR buf: Payload; VAR n: INTEGER; s: ARRAY OF CHAR);
    VAR i, j, code: INTEGER; ch: CHAR; decoder: UTF8.Decoder;
  BEGIN
    Put(buf, n, 22X); i := 0;
    WHILE (n >= 0) & (s[i] # 0X) DO
      ch := s[i];
      IF ch < 20X THEN
        Text(buf, n, "\u00"); Put(buf, n, Hex(ORD(ch) DIV 16)); Put(buf, n, Hex(ORD(ch) MOD 16));
        INC(i)
      ELSIF ch < 80X THEN
        IF (ch = 22X) OR (ch = 5CX) THEN Put(buf, n, 5CX) END;
        Put(buf, n, ch); INC(i)
      ELSE
        UTF8.Init(decoder); j := i;
        REPEAT code := UTF8.Feed(decoder, ORD(s[j])); INC(j)
        UNTIL (code # UTF8.more) OR (s[j] = 0X);
        IF code < 0 THEN Text(buf, n, "\uFFFD"); INC(i)
        ELSE WHILE i < j DO Put(buf, n, s[i]); INC(i) END
        END
      END
    END;
    Put(buf, n, 22X)
  END Quoted;

  PROCEDURE Key(VAR buf: Payload; VAR n: INTEGER; name: ARRAY OF CHAR);
  BEGIN Put(buf, n, 22X); Text(buf, n, name); Put(buf, n, 22X); Put(buf, n, ":")
  END Key;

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

  PROCEDURE Encode(VAR buf: Payload; VAR n: INTEGER; item: Record);
    VAR level: INTEGER;
  BEGIN
    Put(buf, n, "{");
    IF item.timestamp[0] # 0X THEN
      Key(buf, n, "timeUnixNano"); Quoted(buf, n, item.timestamp); Put(buf, n, ",")
    END;
    Key(buf, n, "severityNumber"); level := Severity(item.level);
    IF level >= 10 THEN Put(buf, n, CHR(ORD("0")+level DIV 10)) END;
    Put(buf, n, CHR(ORD("0")+level MOD 10)); Put(buf, n, ",");
    Key(buf, n, "body"); Put(buf, n, "{");
    Key(buf, n, "stringValue"); Quoted(buf, n, item.message); Text(buf, n, "}}")
  END Encode;

  PROCEDURE Batch(VAR buf: Payload; VAR records: ARRAY OF Record;
      first, count: INTEGER; service: ARRAY OF CHAR; VAR used: INTEGER): INTEGER;
    VAR n, before: INTEGER; fit: BOOLEAN;
  BEGIN
    n := 0; used := 0; fit := TRUE;
    Put(buf, n, "{"); Key(buf, n, "resourceLogs"); Text(buf, n, "[{");
    Key(buf, n, "resource"); Put(buf, n, "{");
    Key(buf, n, "attributes"); Text(buf, n, "[{");
    Key(buf, n, "key"); Quoted(buf, n, "service.name"); Put(buf, n, ",");
    Key(buf, n, "value"); Put(buf, n, "{");
    Key(buf, n, "stringValue"); Quoted(buf, n, service); Text(buf, n, "}}]},");
    Key(buf, n, "scopeLogs"); Text(buf, n, "[{");
    Key(buf, n, "scope"); Put(buf, n, "{"); Key(buf, n, "name"); Quoted(buf, n, "POCC");
    Text(buf, n, "},"); Key(buf, n, "logRecords"); Put(buf, n, "[");
    WHILE fit & (used < count) DO
      before := n;
      IF used > 0 THEN Put(buf, n, ",") END;
      Encode(buf, n, records[(first+used) MOD LEN(records)]);
      fit := (n >= 0) & (n <= PayloadSize-7);
      IF fit THEN INC(used) ELSE n := before END
    END;
    Text(buf, n, "]}]}]}");
    IF n >= 0 THEN buf[n] := 0X END
    RETURN n
  END Batch;

  PROCEDURE Acknowledge(VAR body: ARRAY OF CHAR; VAR rejected: INTEGER): INTEGER;
    VAR r: StringRiders.Rider; start, pos, length, kind, i, value, status: INTEGER; ch: CHAR;
  BEGIN
    StringRiders.Open(r, body); J.Validate(r); start := 0; P.Skip(r, start); status := BadResponse;
    IF (J.res = J.done) & (P.At(r, start) = "{") THEN
      J.Search(r, "partialSuccess", pos, length, kind);
      IF (J.res = J.notFound) OR ((J.res = J.done) & (kind = P.null)) THEN status := OK
      ELSIF (J.res = J.done) & (kind = P.object) THEN
        status := Partial; rejected := 0;
        J.Search(r, "partialSuccess.rejectedLogRecords", pos, length, kind);
        IF J.res = J.done THEN
          i := 0; value := 0; rejected := -1;
          IF kind = P.string THEN INC(pos); DEC(length, 2) END;
          IF ((kind = P.number) OR (kind = P.string)) & (length > 0) & (length <= 6) THEN
            WHILE i < length DO
              ch := P.At(r, pos+i);
              IF (ch >= "0") & (ch <= "9") & (value >= 0) THEN
                value := value*10 + ORD(ch)-ORD("0")
              ELSE value := -1
              END;
              INC(i)
            END;
            rejected := value
          END
        END
      END
    END
    RETURN status
  END Acknowledge;

  PROCEDURE Send*(host: ARRAY OF CHAR; port, timeout: INTEGER; service: ARRAY OF CHAR;
      VAR records: ARRAY OF Record; first, count: INTEGER; VAR used: INTEGER; VAR info: Reply): INTEGER;
    VAR payload: Payload; body: ARRAY ResponseSize+1 OF CHAR; length, status: INTEGER; received: BOOLEAN;
  BEGIN
    CLEAR(info); status := Invalid; used := 0;
    IF ValidHost(host) & (port > 0) & (port <= 65535) & (timeout > 0) &
        (first >= 0) & (first < LEN(records)) & (count > 0) & (count <= LEN(records)) THEN
      length := Batch(payload, records, first, count, service, used);
      IF (length > 0) & (used > 0) THEN
        received := OTLPHTTP.Post(host, port, timeout, payload, length, body,
          info.httpStatus, info.netStatus, info.retryAfter);
        IF info.httpStatus = 200 THEN
          IF received THEN status := Acknowledge(body, info.rejected) ELSE status := BadResponse END
        ELSIF (info.httpStatus = 429) OR (info.httpStatus = 502) OR
            (info.httpStatus = 503) OR (info.httpStatus = 504) THEN status := Retry
        ELSIF info.httpStatus = 0 THEN
          IF (info.netStatus # TCPNet.OK) & (info.netStatus # TCPNet.Protocol) THEN status := Retry
          ELSE status := BadResponse
          END
        ELSE status := Rejected
        END
      END
    END
    RETURN status
  END Send;
END OTLPLogs.
