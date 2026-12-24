MODULE OTLPHTTP;
  (*Bounded HTTP/1.1 exchange for OTLP JSON acknowledgements.*)
  IMPORT TCPNet, Timers;
  CONST CR = 0DX; LF = 0AX; MaxHeaders = 4096; RetryLimit = 30;
    PayloadSize* = 8192; ResponseSize = 1024;
  TYPE Payload* = ARRAY PayloadSize+1 OF CHAR;
    Response* = RECORD
      body*: ARRAY ResponseSize+1 OF CHAR;
      code*, net*, retryAfter*: INTEGER
    END;
    Stream = RECORD
    conn: TCPNet.Connection;
    start, timeout, status, pos, count: INTEGER;
    buf: ARRAY 256 OF BYTE
  END;

  PROCEDURE AlphaNum(ch: CHAR): BOOLEAN;
  BEGIN
    RETURN (ch >= "A") & (ch <= "Z") OR (ch >= "a") & (ch <= "z") OR
      (ch >= "0") & (ch <= "9")
  END AlphaNum;

  PROCEDURE Number(n: INTEGER; VAR s: ARRAY OF CHAR);
    VAR digits: ARRAY 6 OF CHAR; i, j: INTEGER;
  BEGIN
    i := 0;
    REPEAT
      digits[i] := CHR(ORD("0") + n MOD 10); INC(i); n := n DIV 10
    UNTIL n = 0;
    FOR j := 0 TO i-1 DO s[j] := digits[i-j-1] END;
    s[i] := 0X
  END Number;

  PROCEDURE TimeLeft(VAR io: Stream): INTEGER;
    VAR left: INTEGER;
  BEGIN
    left := io.timeout - (Timers.Time() - io.start);
    IF left <= 0 THEN io.status := TCPNet.Timeout END
    RETURN left
  END TimeLeft;

  PROCEDURE Flush(VAR io: Stream);
    VAR left, sent: INTEGER;
  BEGIN
    IF (io.status = TCPNet.OK) & (io.count > 0) THEN
      left := TimeLeft(io);
      IF left > 0 THEN
        io.status := TCPNet.Send(io.conn, io.buf, io.count, left, sent);
        IF (io.status = TCPNet.OK) & (sent # io.count) THEN io.status := TCPNet.Protocol END
      END;
      io.count := 0
    END
  END Flush;

  PROCEDURE Write(VAR io: Stream; s: ARRAY OF CHAR);
    VAR i: INTEGER;
  BEGIN
    i := 0;
    WHILE (io.status = TCPNet.OK) & (s[i] # 0X) DO
      io.buf[io.count] := ORD(s[i]); INC(io.count); INC(i);
      IF io.count = LEN(io.buf) THEN Flush(io) END
    END
  END Write;


  PROCEDURE Send(VAR io: Stream; host: ARRAY OF CHAR; port: INTEGER;
      path, request: ARRAY OF CHAR; length: INTEGER);
    VAR digits: ARRAY 7 OF CHAR;
  BEGIN
    Write(io, "POST "); Write(io, path); Write(io, " HTTP/1.1"); Write(io, $0D0A00$);
    Write(io, "Host: "); Write(io, host); Write(io, ":"); Number(port, digits); Write(io, digits);
    Write(io, $0D0A00$); Write(io, "Connection: close"); Write(io, $0D0A00$);
    Write(io, "Content-Type: application/json"); Write(io, $0D0A00$);
    Write(io, "Accept: application/json"); Write(io, $0D0A00$);
    Write(io, "Content-Length: "); Number(length, digits); Write(io, digits); Write(io, $0D0A0D0A00$);
    Write(io, request); Flush(io)
  END Send;

  PROCEDURE Read(VAR io: Stream): INTEGER;
    VAR left, b: INTEGER;
  BEGIN
    b := -1;
    IF (io.status = TCPNet.OK) & (io.pos = io.count) THEN
      left := TimeLeft(io);
      IF left > 0 THEN
        io.pos := 0;
        io.status := TCPNet.Receive(io.conn, io.buf, LEN(io.buf), left, io.count);
        IF (io.status = TCPNet.OK) & (io.count = 0) THEN io.status := TCPNet.Protocol END
      END
    END;
    IF io.status = TCPNet.OK THEN b := io.buf[io.pos]; INC(io.pos) END
    RETURN b
  END Read;

  PROCEDURE ReadLine(VAR io: Stream; VAR line: ARRAY OF CHAR; VAR budget: INTEGER): INTEGER;
    VAR n, b: INTEGER;
  BEGIN
    n := 0; b := Read(io);
    WHILE (budget > 2) & (n < LEN(line)-1) & ((b = 9) OR (b >= 32) & (b # 127)) DO
      line[n] := CHR(b); INC(n); DEC(budget); b := Read(io)
    END;
    IF (budget >= 2) & (b = ORD(CR)) & (Read(io) = ORD(LF)) THEN
      DEC(budget, 2); line[n] := 0X
    ELSE n := -1
    END
    RETURN n
  END ReadLine;

  PROCEDURE ReadStatus(line: ARRAY OF CHAR; n: INTEGER): INTEGER;
    VAR status, i: INTEGER;
  BEGIN
    status := 0;
    IF (n >= 12) & (line[0] = "H") & (line[1] = "T") & (line[2] = "T") & (line[3] = "P") &
        (line[4] = "/") & (line[5] = "1") & (line[6] = ".") & ((line[7] = "0") OR (line[7] = "1")) &
        (line[8] = " ") & ((n = 12) OR (line[12] = " ")) THEN
      i := 9;
      WHILE (i < 12) & (line[i] >= "0") & (line[i] <= "9") DO
        status := status*10 + ORD(line[i])-ORD("0"); INC(i)
      END;
      IF (i # 12) OR (status < 100) OR (status > 599) THEN status := 0 END
    END
    RETURN status
  END ReadStatus;

  PROCEDURE HeaderName(VAR line: ARRAY OF CHAR): INTEGER;
    VAR i: INTEGER; ch: CHAR;
  BEGIN
    i := 0; ch := line[i];
    WHILE AlphaNum(ch) OR (ch = "-") OR (ch = "_") DO
      IF (ch >= "A") & (ch <= "Z") THEN line[i] := CHR(ORD(ch)+32) END;
      INC(i); ch := line[i]
    END;
    IF (i > 0) & (ch = ":") THEN line[i] := 0X; INC(i) ELSE i := -1 END
    RETURN i
  END HeaderName;

  PROCEDURE BodySize(line: ARRAY OF CHAR; i, maximum: INTEGER): INTEGER;
    VAR n, start: INTEGER;
  BEGIN
    WHILE (line[i] = " ") OR (line[i] = 09X) DO INC(i) END;
    start := i; n := 0;
    WHILE (line[i] >= "0") & (line[i] <= "9") DO
      IF n <= maximum THEN n := n*10 + ORD(line[i])-ORD("0") END;
      INC(i)
    END;
    IF i = start THEN n := -1 END;
    WHILE (line[i] = " ") OR (line[i] = 09X) DO INC(i) END;
    IF line[i] # 0X THEN n := -1 END
    RETURN n
  END BodySize;


  PROCEDURE Chunked(line: ARRAY OF CHAR; i: INTEGER): BOOLEAN;
    VAR token: ARRAY 8 OF CHAR; j: INTEGER; ch: CHAR;
  BEGIN
    WHILE (line[i] = " ") OR (line[i] = 09X) DO INC(i) END;
    j := 0;
    WHILE (j < LEN(token)-1) & (line[i] # 0X) & (line[i] # " ") & (line[i] # 09X) DO
      ch := line[i]; IF (ch >= "A") & (ch <= "Z") THEN ch := CHR(ORD(ch)+32) END;
      token[j] := ch; INC(i); INC(j)
    END;
    token[j] := 0X;
    WHILE (line[i] = " ") OR (line[i] = 09X) DO INC(i) END
    RETURN (token = "chunked") & (line[i] = 0X)
  END Chunked;

  PROCEDURE ChunkSize(line: ARRAY OF CHAR; maximum: INTEGER): INTEGER;
    VAR i, size, digit: INTEGER; ch: CHAR;
  BEGIN
    i := 0; size := 0;
    REPEAT
      ch := line[i]; digit := -1;
      IF (ch >= "0") & (ch <= "9") THEN digit := ORD(ch)-ORD("0")
      ELSIF (ch >= "a") & (ch <= "f") THEN digit := ORD(ch)-ORD("a")+10
      ELSIF (ch >= "A") & (ch <= "F") THEN digit := ORD(ch)-ORD("A")+10
      END;
      IF digit >= 0 THEN size := size*16 + digit; INC(i) END
    UNTIL (digit < 0) OR (size > maximum);
    IF (i = 0) OR (size > maximum) OR ((ch # 0X) & (ch # ";") & (ch # " ") & (ch # 09X)) THEN size := -1 END
    RETURN size
  END ChunkSize;

  PROCEDURE ReadBytes(VAR io: Stream; VAR body: ARRAY OF CHAR; VAR used: INTEGER; size: INTEGER): BOOLEAN;
    VAR b: INTEGER;
  BEGIN
    WHILE (size > 0) & (io.status = TCPNet.OK) DO
      b := Read(io);
      IF b > 0 THEN body[used] := CHR(b); INC(used); DEC(size)
      ELSIF b = 0 THEN io.status := TCPNet.Protocol
      END
    END
    RETURN size = 0
  END ReadBytes;

  PROCEDURE ReadChunks(VAR io: Stream; VAR body: ARRAY OF CHAR; VAR used, budget: INTEGER): BOOLEAN;
    VAR line: ARRAY 513 OF CHAR; n, size: INTEGER; ok: BOOLEAN;
  BEGIN
    ok := TRUE;
    REPEAT
      n := ReadLine(io, line, budget); size := -1;
      IF n > 0 THEN size := ChunkSize(line, LEN(body)-1-used) END;
      ok := size >= 0;
      IF size > 0 THEN
        ok := ReadBytes(io, body, used, size) & (Read(io) = ORD(CR)) & (Read(io) = ORD(LF))
      END
    UNTIL ~ok OR (size = 0);
    IF ok THEN REPEAT n := ReadLine(io, line, budget) UNTIL n <= 0; ok := n = 0 END
    RETURN ok
  END ReadChunks;

  PROCEDURE Receive(VAR io: Stream; VAR body: ARRAY OF CHAR; VAR code, retryAfter: INTEGER): BOOLEAN;
    VAR line: ARRAY 513 OF CHAR; n, i, size, budget, used, b: INTEGER;
      chunks, ok: BOOLEAN;
  BEGIN
    budget := MaxHeaders; size := -1; used := 0; chunks := FALSE;
    n := ReadLine(io, line, budget); code := ReadStatus(line, n);
    ok := code >= 200;
    WHILE ok & (n # 0) DO
      n := ReadLine(io, line, budget);
      IF n < 0 THEN ok := FALSE
      ELSIF n > 0 THEN
        i := HeaderName(line); ok := i >= 0;
        IF ok THEN
          IF line = "content-length" THEN
            ok := size < 0; size := BodySize(line, i, LEN(body)-1); ok := ok & (size >= 0)
          ELSIF line = "transfer-encoding" THEN ok := ~chunks & Chunked(line, i); chunks := TRUE
          ELSIF line = "retry-after" THEN
            i := BodySize(line, i, RetryLimit);
            IF i >= 0 THEN
              IF i > RetryLimit THEN i := RetryLimit END;
              retryAfter := i * 1000
            END
          END
        END
      END
    END;
    IF ok & (code = 200) THEN
      IF chunks THEN ok := (size < 0) & ReadChunks(io, body, used, budget)
      ELSIF size >= 0 THEN ok := (size < LEN(body)) & ReadBytes(io, body, used, size)
      ELSE
        b := Read(io);
        WHILE (b > 0) & (used < LEN(body)-1) DO
          body[used] := CHR(b); INC(used); b := Read(io)
        END;
        ok := (b < 0) & (io.status = TCPNet.Closed);
        IF ok THEN io.status := TCPNet.OK END
      END
    END;
    body[used] := 0X
    RETURN ok
  END Receive;

  PROCEDURE Post*(host: ARRAY OF CHAR; port, timeout: INTEGER; path: ARRAY OF CHAR;
      VAR request: Payload; length: INTEGER; VAR response: Response): BOOLEAN;
    VAR io: Stream; ok: BOOLEAN; closed: INTEGER;
  BEGIN
    response.code := 0; response.retryAfter := 0; response.body[0] := 0X; ok := FALSE;
    io.start := Timers.Time(); io.timeout := timeout; io.count := 0; io.pos := 0;
    io.status := TCPNet.Status();
    IF io.status # TCPNet.OK THEN io.status := TCPNet.Init(timeout) END;
    IF io.status = TCPNet.OK THEN io.status := TCPNet.Open(host, port, timeout, io.conn) END;
    IF io.status = TCPNet.OK THEN
      Send(io, host, port, path, request, length);
      IF io.status = TCPNet.OK THEN
        io.count := 0; ok := Receive(io, response.body, response.code, response.retryAfter)
      END;
      closed := TCPNet.Close(io.conn, timeout)
    END;
    response.net := io.status
    RETURN ok
  END Post;
END OTLPHTTP.
