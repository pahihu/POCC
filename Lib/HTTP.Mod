MODULE HTTP;
  IMPORT O := COberon, TCPNet, Timers, Modules := ModuleInfo;

  CONST MaxURL* = 2048; MaxQuery* = 1024;
    Timeout* = 5000; MaxHeaders* = 4096; MaxRoutes = 8; MaxPrefix = 63;
    CR = 0DX; LF = 0AX; EOF = 0X;

  TYPE
    Path* = ARRAY MaxURL + 1 OF CHAR;
    QueryText* = ARRAY MaxQuery + 1 OF CHAR;
    Request* = RECORD
      path*, parameters*: Path;
      query*: QueryText;
      head*, post*: BOOLEAN
    END;
    Handler* = PROCEDURE;
    Upgrade* = PROCEDURE(): BOOLEAN;
    FileHandler* = PROCEDURE(VAR buffer: ARRAY OF BYTE);
    PostRoute* = PROCEDURE(): BOOLEAN;
    HeadReader* = PROCEDURE(): INTEGER;
    PostHandler* = PROCEDURE(handler: Handler; VAR buffer: ARRAY OF BYTE);
    Route = RECORD prefix: ARRAY MaxPrefix + 1 OF CHAR; handler: Handler END;

  VAR request*: Request;
    files: FileHandler;
    post: PostHandler; postRoute: PostRoute; commands: BOOLEAN;
    upgrade: Upgrade; headReader: HeadReader;
    routes: ARRAY MaxRoutes OF Route;
    routeCount: INTEGER;
    active, responded, writing: BOOLEAN;
    owner: O.Task;
    conn: TCPNet.Connection;
    deadline, inputPos, inputEnd: INTEGER;
    input: ARRAY 128 OF BYTE;
    receiveRing: ARRAY MaxURL OF BYTE;
    output: ARRAY 512 OF BYTE;
    outLen: INTEGER;

  PROCEDURE Register*(prefix: ARRAY OF CHAR; handler: Handler): BOOLEAN;
    VAR n, i: INTEGER; ok: BOOLEAN;
  BEGIN
    n := 0;
    WHILE (n < LEN(prefix)) & (prefix[n] # 0X) DO INC(n) END;
    ok := (n > 0) & (n <= MaxPrefix) & (n < LEN(prefix)) &
      (prefix[0] = "/") & (handler # NIL) & (routeCount < MaxRoutes);
    IF ok THEN
      FOR i := 0 TO n DO routes[routeCount].prefix[i] := prefix[i] END;
      routes[routeCount].handler := handler; INC(routeCount)
    END
    RETURN ok
  END Register;

  PROCEDURE SetFiles*(handler: FileHandler);
  BEGIN files := handler
  END SetFiles;

  PROCEDURE SetPost*(handler: PostHandler);
  BEGIN post := handler
  END SetPost;

  PROCEDURE SetPostRoute*(handler: PostRoute);
  BEGIN postRoute := handler
  END SetPostRoute;

  PROCEDURE SetCommands*(enabled: BOOLEAN);
  BEGIN commands := enabled
  END SetCommands;

  PROCEDURE SetUpgrade*(handler: Upgrade);
  BEGIN upgrade := handler
  END SetUpgrade;

  PROCEDURE SetHeadReader*(reader: HeadReader);
  BEGIN headReader := reader
  END SetHeadReader;

  PROCEDURE SetReadTimeout*(timeout: INTEGER);
  BEGIN deadline := Timers.Time() + timeout
  END SetReadTimeout;

  PROCEDURE InputReady(): BOOLEAN;
    VAR left: INTEGER;
  BEGIN
    left := deadline - Timers.Time();
    IF (left > 0) & (inputPos = inputEnd) THEN
      inputPos := 0;
      IF TCPNet.Receive(conn, input, LEN(input), left, inputEnd) # TCPNet.OK THEN
        inputEnd := 0
      END
    END
    RETURN (left > 0) & (inputPos < inputEnd)
  END InputReady;

  PROCEDURE ReadByte*(): INTEGER;
    VAR b: INTEGER;
  BEGIN
    b := -1;
    IF InputReady() THEN b := input[inputPos]; INC(inputPos) END
    RETURN b
  END ReadByte;

  PROCEDURE ReadBytes*(VAR data: ARRAY OF BYTE; length: INTEGER): INTEGER;
    VAR n, count, i: INTEGER;
  BEGIN
    n := 0;
    WHILE (n < length) & InputReady() DO
      count := inputEnd - inputPos;
      IF count > length - n THEN count := length - n END;
      FOR i := 0 TO count - 1 DO data[n+i] := input[inputPos+i] END;
      INC(inputPos, count); INC(n, count)
    END
    RETURN n
  END ReadBytes;

  PROCEDURE Next(): CHAR;
    VAR b: INTEGER;
  BEGIN
    b := ReadByte();
    IF b < 0 THEN b := 0 END
    RETURN CHR(b)
  END Next;

  PROCEDURE* Hex(ch: CHAR): INTEGER;
    VAR n: INTEGER;
  BEGIN
    n := -1;
    IF (ch >= "0") & (ch <= "9") THEN n := ORD(ch) - ORD("0")
    ELSIF (ch >= "A") & (ch <= "F") THEN n := ORD(ch) - ORD("A") + 10
    ELSIF (ch >= "a") & (ch <= "f") THEN n := ORD(ch) - ORD("a") + 10
    END
    RETURN n
  END Hex;

  PROCEDURE DecodeChar(text: ARRAY OF CHAR; VAR i: INTEGER; end: INTEGER; form: BOOLEAN): CHAR;
    VAR ch: CHAR; hi, lo, n: INTEGER;
  BEGIN
    ch := text[i]; INC(i);
    IF ch = "%" THEN
      ch := EOF;
      IF end - i >= 2 THEN
        hi := Hex(text[i]); lo := Hex(text[i+1]); INC(i, 2);
        n := 16*hi + lo;
        IF (hi >= 0) & (lo >= 0) & (n >= 32) & (n < 127) THEN ch := CHR(n) END
      END
    ELSIF form & (ch = "+") THEN ch := " "
    END
    RETURN ch
  END DecodeChar;

  PROCEDURE DecodePath(VAR path: ARRAY OF CHAR; end: INTEGER): BOOLEAN;
    VAR i, n: INTEGER; ch: CHAR;
  BEGIN
    i := 0; n := 0; ch := "/";
    WHILE (i < end) & (ch # EOF) DO
      IF path[i] = "/" THEN ch := "/"; INC(i)
      ELSE
        ch := DecodeChar(path, i, end, FALSE);
        IF (ch = "/") OR (ch = "\") THEN ch := EOF END
      END;
      path[n] := ch; INC(n)
    END;
    path[n] := 0X
    RETURN ch # EOF
  END DecodePath;

  PROCEDURE Query*(name: ARRAY OF CHAR; VAR value: ARRAY OF CHAR): BOOLEAN;
    (*First matching form key. Split raw delimiters before percent decoding.*)
    VAR i, last, key, k, n: INTEGER; ch: CHAR; equal, found, ok: BOOLEAN;
  BEGIN
    i := 0; last := 0; found := FALSE; ok := FALSE;
    WHILE request.query[last] # 0X DO INC(last) END;
    IF LEN(value) > 0 THEN value[0] := 0X END;
    WHILE (i < last) & ~found DO
      key := i;
      WHILE (i < last) & (request.query[i] # "=") & (request.query[i] # "&") DO INC(i) END;
      k := 0; equal := TRUE;
      WHILE (key < i) & equal DO
        ch := DecodeChar(request.query, key, i, TRUE);
        equal := (k < LEN(name)) & (name[k] # 0X) & (name[k] = ch); INC(k)
      END;
      found := equal & (k < LEN(name)) & (name[k] = 0X);
      IF (i < last) & (request.query[i] = "=") THEN INC(i) END;
      key := i;
      WHILE (i < last) & (request.query[i] # "&") DO INC(i) END;
      IF found THEN
        n := 0;
        WHILE (key < i) & (n < LEN(value) - 1) DO
          value[n] := DecodeChar(request.query, key, i, TRUE); INC(n)
        END;
        ok := (key = i) & (LEN(value) > 0);
        IF ok THEN value[n] := 0X ELSE
          IF LEN(value) > 0 THEN value[0] := 0X END
        END
      END;
      INC(i)
    END
    RETURN ok
  END Query;

  PROCEDURE ReadTarget(VAR ch: CHAR): INTEGER;
    VAR total, pathLen, parLen, queryLen, part, i: INTEGER; decoded: CHAR;
  BEGIN
    total := 0; pathLen := 0; parLen := 0; queryLen := 0; part := 0;
    WHILE (ch > " ") & (ch < 7FX) & (ch # "#") & (total <= MaxURL) &
          (queryLen <= MaxQuery) DO
      INC(total);
      IF (part < 2) & (ch = "?") THEN part := 2
      ELSIF (part = 0) & (ch = ";") THEN part := 1
      ELSIF part = 0 THEN request.path[pathLen] := ch; INC(pathLen)
      ELSIF part = 1 THEN request.parameters[parLen] := ch; INC(parLen)
      ELSE request.query[queryLen] := ch; INC(queryLen)
      END;
      ch := Next()
    END;
    i := 0; decoded := "/";
    IF (total > MaxURL) OR (queryLen > MaxQuery) THEN i := 414
    ELSIF (ch # " ") OR (pathLen = 0) OR (request.path[0] # "/") THEN i := 400
    ELSE
      request.query[queryLen] := 0X; request.parameters[parLen] := 0X;
      WHILE (i < queryLen) & (decoded # EOF) DO
        decoded := DecodeChar(request.query, i, queryLen, FALSE)
      END;
      i := 0;
      WHILE (i < parLen) & (decoded # EOF) DO
        decoded := DecodeChar(request.parameters, i, parLen, FALSE)
      END;
      IF (decoded = EOF) OR ~DecodePath(request.path, pathLen) THEN i := 400
      ELSE i := 200
      END
    END
    RETURN i
  END ReadTarget;

  PROCEDURE HeaderChar*(VAR left: INTEGER): CHAR;
    VAR ch: CHAR;
  BEGIN
    ch := EOF;
    IF left > 0 THEN ch := Next(); DEC(left) END
    RETURN ch
  END HeaderChar;

  PROCEDURE EndHeaderLine*(VAR ch: CHAR; VAR left: INTEGER): BOOLEAN;
  BEGIN
    WHILE ((ch >= " ") & (ch < 7FX)) OR (ch = 09X) DO ch := HeaderChar(left) END
    RETURN (ch = CR) & (HeaderChar(left) = LF)
  END EndHeaderLine;

  PROCEDURE ReadHeaders(): INTEGER;
    VAR left, status: INTEGER; ch: CHAR;
  BEGIN
    left := MaxHeaders; status := 200; ch := HeaderChar(left);
    WHILE (ch # CR) & (status = 200) DO
      IF EndHeaderLine(ch, left) THEN ch := HeaderChar(left) ELSE status := 400 END
    END;
    IF (status = 200) & (HeaderChar(left) # LF) THEN status := 400 END
    RETURN status
  END ReadHeaders;

  PROCEDURE ReadRequest(): INTEGER;
    VAR ch: CHAR; method: ARRAY 16 OF CHAR; version: ARRAY 9 OF CHAR;
      n, status: INTEGER;
  BEGIN
    request.path[0] := 0X; request.parameters[0] := 0X; request.query[0] := 0X;
    request.head := FALSE; request.post := FALSE;
    n := 0; ch := Next();
    WHILE (ch > " ") & (ch < 7FX) & (n < LEN(method)-1) DO
      method[n] := ch; INC(n); ch := Next()
    END;
    method[n] := 0X; status := 400;
    IF (n > 0) & (ch = " ") THEN
      request.head := method = "HEAD"; request.post := method = "POST";
      ch := Next(); status := ReadTarget(ch);
      IF status = 200 THEN
        FOR n := 0 TO LEN(version)-2 DO version[n] := Next() END;
        version[LEN(version)-1] := 0X;
        (*Accept the same fixed-length request format from HTTP/1.1 clients.*)
        IF ((version # "HTTP/1.0") & (version # "HTTP/1.1")) OR
            (Next() # CR) OR (Next() # LF) THEN status := 400
        ELSIF (upgrade # NIL) & (version = "HTTP/1.1") & (method = "GET") & upgrade() THEN
          status := 0
        ELSIF headReader # NIL THEN
          IF (method = "GET") OR request.head OR request.post THEN status := headReader()
          ELSE status := 501
          END
        ELSIF ~(request.post & ((post # NIL) OR (postRoute # NIL))) THEN
          status := ReadHeaders();
          IF (status = 200) & (method # "GET") & ~request.head THEN status := 501 END
        END
      END
    END
    RETURN status
  END ReadRequest;

  PROCEDURE Flush;
    VAR count: INTEGER;
  BEGIN
    IF writing & (outLen > 0) THEN
      writing := TCPNet.Send(conn, output, outLen, Timeout, count) = TCPNet.OK
    END;
    outLen := 0
  END Flush;

  PROCEDURE Text(text: ARRAY OF CHAR);
    VAR i: INTEGER;
  BEGIN
    i := 0;
    WHILE writing & (i < LEN(text)) & (text[i] # 0X) DO
      output[outLen] := ORD(text[i]); INC(outLen); INC(i);
      IF outLen = LEN(output) THEN Flush END
    END
  END Text;

  PROCEDURE Line;
  BEGIN
    Text($0D0A00$)
  END Line;

  PROCEDURE Length(n: INTEGER);
    VAR digits: ARRAY 11 OF CHAR; i, j: INTEGER;
  BEGIN
    i := LEN(digits)-1; digits[i] := 0X;
    REPEAT
      DEC(i); digits[i] := CHR(ORD("0") + n MOD 10); n := n DIV 10
    UNTIL n = 0;
    j := 0;
    WHILE digits[i] # 0X DO digits[j] := digits[i]; INC(i); INC(j) END;
    digits[j] := 0X; Text(digits)
  END Length;

  PROCEDURE Header(status, length: INTEGER; mime, location: ARRAY OF CHAR);
  BEGIN
    responded := TRUE; Text("HTTP/1.0 ");
    IF status = 200 THEN Text("200 OK")
    ELSIF status = 303 THEN Text("303 See Other")
    ELSIF status = 400 THEN Text("400 Bad Request")
    ELSIF status = 404 THEN Text("404 Not Found")
    ELSIF status = 409 THEN Text("409 Conflict")
    ELSIF status = 411 THEN Text("411 Length Required")
    ELSIF status = 413 THEN Text("413 Content Too Large")
    ELSIF status = 414 THEN Text("414 URI Too Long")
    ELSIF status = 415 THEN Text("415 Unsupported Media Type")
    ELSIF status = 501 THEN Text("501 Not Implemented")
    ELSE Text("503 Service Unavailable")
    END;
    Line; Text("Content-Type: "); Text(mime);
    IF (mime = "text/xml") OR (mime = "application/json") OR (mime = "text/javascript") OR
        (mime = "text/css") THEN Text("; charset=UTF-8")
    ELSIF mime # "text/html; charset=UTF-8" THEN Text("; charset=US-ASCII")
    END;
    Line;
    IF mime = "application/json" THEN Text("Cache-Control: no-store"); Line END;
    IF length >= 0 THEN Text("Content-Length: "); Length(length); Line END;
    IF location[0] # 0X THEN Text("Location: "); Text(location); Line END;
    Text("Connection: close"); Line; Line
  END Header;

  PROCEDURE Error*(status: INTEGER);
  BEGIN Header(status, 0, "text/plain", ""); Flush
  END Error;

  PROCEDURE CanReply(): BOOLEAN;
  BEGIN RETURN active & ~responded & (O.CurTask = owner)
  END CanReply;

  PROCEDURE Reply*(body: ARRAY OF CHAR);
    VAR n: INTEGER; ascii: BOOLEAN;
  BEGIN
    IF CanReply() THEN
      n := 0; ascii := TRUE;
      WHILE (n < LEN(body)) & (body[n] # 0X) & ascii DO
        ascii := body[n] < 80X; INC(n)
      END;
      IF ascii THEN
        Header(200, n, "text/plain", "");
        IF ~request.head THEN Text(body) END;
        Flush
      ELSE Error(415)
      END
    END
  END Reply;

  PROCEDURE BeginHTML*(status: INTEGER);
  BEGIN
    IF CanReply() THEN Header(status, -1, "text/html", "") END
  END BeginHTML;

  PROCEDURE WriteHTML*(html: ARRAY OF CHAR);
  BEGIN
    IF active & responded & ~request.head & (O.CurTask = owner) THEN Text(html) END
  END WriteHTML;

  PROCEDURE Redirect*(location: ARRAY OF CHAR);
    VAR i: INTEGER;
  BEGIN
    IF CanReply() THEN
      i := 0;
      WHILE (i < LEN(location)) & (location[i] > " ") & (location[i] < 7FX) & (location[i] # "\") DO INC(i) END;
      IF (i > 0) & (i < LEN(location)) & (location[i] = 0X) &
         (location[0] = "/") & (location[1] # "/") THEN
        Header(303, 0, "text/plain", location)
      ELSE Error(400)
      END
    END
  END Redirect;

  PROCEDURE StartRaw*(header: ARRAY OF CHAR): BOOLEAN;
    VAR ok: BOOLEAN;
  BEGIN
    ok := CanReply();
    IF ok THEN responded := TRUE; Text(header); Flush; ok := writing END
    RETURN ok
  END StartRaw;

  PROCEDURE SendRaw*(VAR data: ARRAY OF BYTE; length: INTEGER): BOOLEAN;
    VAR count: INTEGER; ok: BOOLEAN;
  BEGIN
    ok := active & responded & writing & (O.CurTask = owner);
    IF ok THEN
      writing := TCPNet.Send(conn, data, length, Timeout, count) = TCPNet.OK;
      ok := writing
    END
    RETURN ok
  END SendRaw;

  PROCEDURE BeginResponse*(length: INTEGER; mime: ARRAY OF CHAR): BOOLEAN;
    VAR ok: BOOLEAN;
  BEGIN
    ok := CanReply();
    IF ok THEN Header(200, length, mime, ""); Flush; ok := writing END
    RETURN ok
  END BeginResponse;

  PROCEDURE Command(): Handler;
    VAR i, n: INTEGER; module, command: Modules.ModuleName; result: Handler;
  BEGIN
    i := 1; n := 0; result := NIL;
    WHILE (request.path[i] # 0X) & (request.path[i] # "/") & (n < LEN(module)-1) DO
      module[n] := request.path[i]; INC(i); INC(n)
    END;
    module[n] := 0X;
    IF (n > 0) & (request.path[i] = "/") THEN
      INC(i); n := 0;
      WHILE (request.path[i] # 0X) & (request.path[i] # "/") & (n < LEN(command)-1) DO
        command[n] := request.path[i]; INC(i); INC(n)
      END;
      command[n] := 0X;
      IF (n > 0) & (request.path[i] = 0X) THEN
        result := Modules.FindCommand(Modules.Find(module), command)
      END
    END
    RETURN result
  END Command;

  PROCEDURE Invoke*(handler: Handler);
  BEGIN
    handler;
    IF ~responded THEN Reply("") ELSE Flush END
  END Invoke;

  PROCEDURE Dispatch;
    VAR i, j: INTEGER; handler: Handler;
  BEGIN
    i := 0; handler := NIL;
    WHILE (i < routeCount) & (handler = NIL) DO
      j := 0;
      WHILE (routes[i].prefix[j] # 0X) & (routes[i].prefix[j] = request.path[j]) DO INC(j) END;
      IF routes[i].prefix[j] = 0X THEN handler := routes[i].handler END;
      INC(i)
    END;
    IF (handler = NIL) & commands THEN handler := Command() END;
    IF request.post THEN
      IF post # NIL THEN post(handler, output) ELSE Error(501) END
    ELSIF handler # NIL THEN Invoke(handler)
    ELSIF files # NIL THEN files(output)
    ELSE Error(404)
    END
  END Dispatch;

  PROCEDURE Serve*(connection: TCPNet.Connection);
    (*One request on an already accepted connection. The caller closes it.*)
    VAR status: INTEGER;
  BEGIN
    IF ~active THEN
      active := TRUE; owner := O.CurTask;
      conn := connection; responded := FALSE; writing := TRUE;
      inputPos := 0; inputEnd := 0; outLen := 0;
      deadline := Timers.Time() + Timeout;
      IF TCPNet.AttachReceiveBuffer(conn, receiveRing) = TCPNet.OK THEN
        status := ReadRequest();
        IF status = 200 THEN
          IF request.post & (postRoute # NIL) & postRoute() THEN Flush ELSE Dispatch END
        ELSIF status = 0 THEN Flush ELSE Error(status)
        END
      END;
      owner := NIL; active := FALSE
    END
  END Serve;

  PROCEDURE Run*(port: INTEGER): INTEGER;
    (*Run from a task after TCPNet.Init and optional TCPNet.Join.*)
    VAR connection: TCPNet.Connection; status: INTEGER;
  BEGIN
    status := TCPNet.Invalid;
    IF port > 0 THEN status := TCPNet.ListenBuffered(port, Timeout, receiveRing) END;
    WHILE status = TCPNet.OK DO
      status := TCPNet.Accept(0, connection);
      IF status = TCPNet.OK THEN
        Serve(connection);
        status := TCPNet.Close(connection, Timeout);
        IF status = TCPNet.Invalid THEN status := TCPNet.Status() END
      END
    END
    RETURN status
  END Run;

BEGIN
  files := NIL; post := NIL; upgrade := NIL; routeCount := 0;
  postRoute := NIL; headReader := NIL; commands := TRUE; active := FALSE; owner := NIL
END HTTP.
