MODULE OTLPJSON;
  (*Shared encoding and reply handling for OTLP/HTTP JSON exporters.*)
  IMPORT TCPNet, OTLPHTTP, OTLPPlatform, UTF8, J := JSON, P := JSONParser, StringRiders;

  CONST DefaultPort* = 4318;
    OK* = 0; Partial* = 1; Retry* = 2; Rejected* = 3; Invalid* = 4; BadResponse* = 5;
    PayloadSize* = OTLPHTTP.PayloadSize; EnvelopeEndSize* = 6;
    Logs* = 1; Metrics* = 2;

  TYPE
    Timestamp* = ARRAY 24 OF CHAR;
    Reply* = RECORD
      httpStatus*, netStatus*, retryAfter*, rejected*: INTEGER
    END;
    Payload* = OTLPHTTP.Payload;

  PROCEDURE Now*(VAR text: ARRAY OF CHAR);
  BEGIN OTLPPlatform.Now(text)
  END Now;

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

  PROCEDURE Put*(VAR buf: Payload; VAR n: INTEGER; ch: CHAR);
  BEGIN
    IF n >= 0 THEN
      IF n < PayloadSize THEN buf[n] := ch; INC(n) ELSE n := -1 END
    END
  END Put;

  PROCEDURE Text*(VAR buf: Payload; VAR n: INTEGER; s: ARRAY OF CHAR);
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

  PROCEDURE Quoted*(VAR buf: Payload; VAR n: INTEGER; s: ARRAY OF CHAR);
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

  PROCEDURE Key*(VAR buf: Payload; VAR n: INTEGER; name: ARRAY OF CHAR);
  BEGIN Put(buf, n, 22X); Text(buf, n, name); Put(buf, n, 22X); Put(buf, n, ":")
  END Key;

  PROCEDURE Envelope*(VAR buf: Payload; VAR n: INTEGER; resources, scopes, items, service: ARRAY OF CHAR);
  BEGIN
    n := 0;
    Put(buf, n, "{"); Key(buf, n, resources); Text(buf, n, "[{");
    Key(buf, n, "resource"); Put(buf, n, "{");
    Key(buf, n, "attributes"); Text(buf, n, "[{");
    Key(buf, n, "key"); Quoted(buf, n, "service.name"); Put(buf, n, ",");
    Key(buf, n, "value"); Put(buf, n, "{");
    Key(buf, n, "stringValue"); Quoted(buf, n, service); Text(buf, n, "}}]},");
    Key(buf, n, scopes); Text(buf, n, "[{");
    Key(buf, n, "scope"); Put(buf, n, "{"); Key(buf, n, "name"); Quoted(buf, n, "POCC");
    Text(buf, n, "},"); Key(buf, n, items); Put(buf, n, "[");
  END Envelope;

  PROCEDURE Finish*(VAR buf: Payload; VAR n: INTEGER);
  BEGIN
    Text(buf, n, "]}]}]}");
    IF n >= 0 THEN buf[n] := 0X END
  END Finish;

  PROCEDURE Acknowledge(VAR body: ARRAY OF CHAR; rejectedField: ARRAY OF CHAR; VAR rejected: INTEGER): INTEGER;
    VAR r: StringRiders.Rider; start, pos, length, kind, i, value, status: INTEGER; ch: CHAR;
  BEGIN
    StringRiders.Open(r, body); J.Validate(r); start := 0; P.Skip(r, start); status := BadResponse;
    IF (J.res = J.done) & (P.At(r, start) = "{") THEN
      J.Search(r, "partialSuccess", pos, length, kind);
      IF (J.res = J.notFound) OR ((J.res = J.done) & (kind = P.null)) THEN status := OK
      ELSIF (J.res = J.done) & (kind = P.object) THEN
        status := Partial; rejected := 0;
        J.Search(r, rejectedField, pos, length, kind);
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
        END;
        IF rejected = 0 THEN
          J.Search(r, "partialSuccess.errorMessage", pos, length, kind);
          IF (J.res = J.notFound) OR ((J.res = J.done) &
              ((kind = P.null) OR ((kind = P.string) & (length = 2)))) THEN status := OK END
        END
      END
    END
    RETURN status
  END Acknowledge;

  PROCEDURE Exchange*(host: ARRAY OF CHAR; port, timeout, signal: INTEGER;
      VAR payload: Payload; length: INTEGER; VAR info: Reply): INTEGER;
    VAR response: OTLPHTTP.Response; path: ARRAY 12 OF CHAR; rejectedField: ARRAY 40 OF CHAR;
      status: INTEGER; received: BOOLEAN;
  BEGIN
    IF signal = Logs THEN path := "/v1/logs"; rejectedField := "partialSuccess.rejectedLogRecords"
    ELSE path := "/v1/metrics"; rejectedField := "partialSuccess.rejectedDataPoints"
    END;
    received := OTLPHTTP.Post(host, port, timeout, path, payload, length, response);
    info.httpStatus := response.code; info.netStatus := response.net; info.retryAfter := response.retryAfter;
    IF info.httpStatus = 200 THEN
      IF received THEN status := Acknowledge(response.body, rejectedField, info.rejected)
      ELSE status := BadResponse
      END
    ELSIF (info.httpStatus = 429) OR (info.httpStatus = 502) OR
        (info.httpStatus = 503) OR (info.httpStatus = 504) THEN status := Retry
    ELSIF info.httpStatus = 0 THEN
      IF (info.netStatus # TCPNet.OK) & (info.netStatus # TCPNet.Protocol) THEN status := Retry
      ELSE status := BadResponse
      END
    ELSE status := Rejected
    END
    RETURN status
  END Exchange;
END OTLPJSON.
