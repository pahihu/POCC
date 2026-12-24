MODULE HTTP;
  IMPORT O := COberon, TCPNet, Timers, Modules, D := FlatDrive, Dir := FlatDir,
         FilePrefix;

  CONST MaxURL* = 2048; MaxQuery* = 1024; DefaultBodyLimit* = 12 * 1024;
    Timeout = 5000; MaxHeaders = 4096; MaxRoutes = 8; MaxPrefix = 63;
    CR = 0DX; LF = 0AX; EOF = 0X;

  TYPE
    Path* = ARRAY MaxURL + 1 OF CHAR;
    QueryText* = ARRAY MaxQuery + 1 OF CHAR;
    Request* = RECORD
      path*, parameters*: Path;
      query*: QueryText;
      head*, post*: BOOLEAN;
      contentLength*: INTEGER;
      bodyFile*: Dir.Name
    END;
    Handler* = PROCEDURE;
    Upgrade* = PROCEDURE(): BOOLEAN;
    FileFilter* = PROCEDURE(name: ARRAY OF CHAR): BOOLEAN;
    Route = RECORD prefix: ARRAY MaxPrefix + 1 OF CHAR; handler: Handler END;

  VAR request*: Request;
    filePrefix*: FilePrefix.Name;
    fileFilter: FileFilter;
    upgrade: Upgrade;
    routes: ARRAY MaxRoutes OF Route;
    bodyLimit*: INTEGER;
    routeCount, bodySerial: INTEGER;
    active, responded, writing: BOOLEAN;
    owner: O.Task;
    conn: TCPNet.Connection;
    deadline, inputPos, inputEnd: INTEGER;
    input: ARRAY 256 OF BYTE;
    receiveRing: ARRAY MaxURL OF BYTE;
    output: ARRAY 512 OF BYTE;
    outLen: INTEGER;
    file, postFile: Dir.File;
    tempName: Dir.Name;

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

  PROCEDURE SetFilePrefix*(prefix: FilePrefix.Name);
    VAR i: INTEGER;
  BEGIN
    i := 0;
    WHILE (i < LEN(filePrefix) - 1) & (prefix[i] # 0X) DO
      filePrefix[i] := prefix[i]; INC(i)
    END;
    filePrefix[i] := 0X
  END SetFilePrefix;

  PROCEDURE SetFileFilter*(filter: FileFilter);
  BEGIN fileFilter := filter
  END SetFileFilter;

  PROCEDURE SetUpgrade*(handler: Upgrade);
  BEGIN upgrade := handler
  END SetUpgrade;

  PROCEDURE SetReadTimeout*(timeout: INTEGER);
  BEGIN deadline := Timers.Time() + timeout
  END SetReadTimeout;

  PROCEDURE SetBodyLimit*(limit: INTEGER);
  BEGIN
    IF limit >= 0 THEN bodyLimit := limit END
  END SetBodyLimit;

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

  PROCEDURE Next(): CHAR;
    VAR b: INTEGER;
  BEGIN
    b := ReadByte();
    IF b < 0 THEN b := 0 END
    RETURN CHR(b)
  END Next;

  PROCEDURE Hex(ch: CHAR): INTEGER;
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

  PROCEDURE HeaderChar(VAR left: INTEGER): CHAR;
    VAR ch: CHAR;
  BEGIN
    ch := EOF;
    IF left > 0 THEN ch := Next(); DEC(left) END
    RETURN ch
  END HeaderChar;

  PROCEDURE White(ch: CHAR): BOOLEAN;
  BEGIN RETURN (ch = " ") OR (ch = 09X)
  END White;

  PROCEDURE ReadContentLength(VAR ch: CHAR; VAR left: INTEGER; limit: INTEGER): INTEGER;
    VAR length, digit, quotient, remainder, status: INTEGER; digits: BOOLEAN;
  BEGIN
    WHILE White(ch) DO ch := HeaderChar(left) END;
    digits := FALSE; length := 0; status := 200;
    quotient := limit DIV 10; remainder := limit MOD 10;
    WHILE (ch >= "0") & (ch <= "9") DO
      digits := TRUE; digit := ORD(ch) - ORD("0");
      IF status = 200 THEN
        IF (length > quotient) OR ((length = quotient) & (digit > remainder)) THEN
          status := 413
        ELSE length := length * 10 + digit
        END
      END;
      ch := HeaderChar(left)
    END;
    WHILE White(ch) DO ch := HeaderChar(left) END;
    IF ~digits OR (ch # CR) THEN status := 400 END;
    IF status = 200 THEN request.contentLength := length END
    RETURN status
  END ReadContentLength;

  PROCEDURE ReadHeaders(): INTEGER;
    VAR left, n, status, sizeStatus, limit: INTEGER; ch: CHAR;
      name: ARRAY 18 OF CHAR; seen: BOOLEAN;
  BEGIN
    left := MaxHeaders; seen := FALSE; status := 200; sizeStatus := 200;
    limit := bodyLimit; ch := HeaderChar(left);
    WHILE (ch # CR) & (status = 200) DO
      IF request.post THEN
        n := 0;
        WHILE (ch > " ") & (ch < 7FX) & (ch # ":") DO
          IF n < LEN(name) THEN
            IF (ch >= "A") & (ch <= "Z") THEN ch := CHR(ORD(ch) + 32) END;
            name[n] := ch; INC(n)
          END;
          ch := HeaderChar(left)
        END;
        IF (ch # ":") OR (n = 0) THEN status := 400
        ELSE
          ch := HeaderChar(left);
          IF n < LEN(name) THEN name[n] := 0X ELSE name[0] := 0X END;
          IF name = "content-length" THEN
            IF seen THEN status := 400
            ELSE
              seen := TRUE; sizeStatus := ReadContentLength(ch, left, limit);
              IF sizeStatus = 400 THEN status := 400 END
            END
          ELSIF name = "transfer-encoding" THEN status := 400
          END
        END
      END;
      IF status = 200 THEN
        WHILE ((ch >= " ") & (ch < 7FX)) OR (ch = 09X) DO ch := HeaderChar(left) END;
        IF (ch # CR) OR (HeaderChar(left) # LF) THEN status := 400
        ELSE ch := HeaderChar(left)
        END
      END
    END;
    IF status = 200 THEN
      IF HeaderChar(left) # LF THEN status := 400
      ELSIF request.post & ~seen THEN status := 411
      ELSE status := sizeStatus
      END
    END
    RETURN status
  END ReadHeaders;

  PROCEDURE ReadRequest(): INTEGER;
    VAR ch: CHAR; method: ARRAY 16 OF CHAR; version: ARRAY 9 OF CHAR;
      n, status: INTEGER;
  BEGIN
    request.path[0] := 0X; request.parameters[0] := 0X; request.query[0] := 0X;
    request.head := FALSE; request.post := FALSE;
    request.bodyFile[0] := 0X; request.contentLength := 0;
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
        ELSE
          status := ReadHeaders();
          IF (status = 200) & (method # "GET") & ~request.head & ~request.post THEN status := 501 END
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
    Line; Text("Content-Type: "); Text(mime); Text("; charset=US-ASCII"); Line;
    IF length >= 0 THEN Text("Content-Length: "); Length(length); Line END;
    IF location[0] # 0X THEN Text("Location: "); Text(location); Line END;
    Text("Connection: close"); Line; Line
  END Header;

  PROCEDURE Error(status: INTEGER);
  BEGIN Header(status, 0, "text/plain", ""); Flush
  END Error;

  PROCEDURE Reply*(body: ARRAY OF CHAR);
    VAR n: INTEGER; ascii: BOOLEAN;
  BEGIN
    IF active & ~responded & (O.CurTask = owner) THEN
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
    IF active & ~responded & (O.CurTask = owner) THEN Header(status, -1, "text/html", "") END
  END BeginHTML;

  PROCEDURE WriteHTML*(html: ARRAY OF CHAR);
  BEGIN
    IF active & responded & ~request.head & (O.CurTask = owner) THEN Text(html) END
  END WriteHTML;

  PROCEDURE Redirect*(location: ARRAY OF CHAR);
    VAR i: INTEGER;
  BEGIN
    IF active & ~responded & (O.CurTask = owner) THEN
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
    ok := active & ~responded & (O.CurTask = owner);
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

  PROCEDURE FileName(VAR name: Dir.Name): BOOLEAN;
    VAR i, j: INTEGER;
  BEGIN
    i := 0; j := 1;
    WHILE filePrefix[i] # 0X DO name[i] := filePrefix[i]; INC(i) END;
    IF i > 0 THEN name[i] := "."; INC(i) END;
    WHILE (i < Dir.MaxName) & (request.path[j] # 0X) & (request.path[j] # "/") DO
      name[i] := request.path[j]; INC(i); INC(j)
    END;
    name[i] := 0X
    RETURN (j > 1) & (request.path[j] = 0X)
  END FileName;

  PROCEDURE ReadChunk(): BOOLEAN;
    VAR n: INTEGER;
  BEGIN
    n := file.size - file.pos;
    IF n > LEN(output) THEN n := LEN(output) END;
    outLen := Dir.Read(file, output, n)
    RETURN (D.res = D.OK) & (outLen = n)
  END ReadChunk;

  PROCEDURE ASCIIChunk(): BOOLEAN;
    VAR i: INTEGER;
  BEGIN
    i := 0;
    WHILE (i < outLen) & (output[i] < 128) DO INC(i) END
    RETURN i = outLen
  END ASCIIChunk;

  PROCEDURE ServeFile;
    VAR name: Dir.Name; i, dot, status: INTEGER;
  BEGIN
    IF file.open THEN Dir.Close(file) END;
    IF file.open THEN Error(503)
    ELSIF ~FileName(name) OR ((fileFilter # NIL) & ~fileFilter(name)) THEN Error(404)
    ELSE
      Dir.OpenExact(file, name);
      IF D.res = D.NotFound THEN Error(404)
      ELSIF D.res # D.OK THEN Error(503)
      ELSE
        (*Validate the encoding before committing a success header.*)
        status := 200;
        WHILE (file.pos < file.size) & (status = 200) DO
          IF ~ReadChunk() THEN status := 503
          ELSIF ~ASCIIChunk() THEN status := 415
          END;
          O.Pause
        END;
        outLen := 0;
        IF status = 200 THEN
          Dir.Seek(file, 0);
          IF D.res # D.OK THEN status := 503 END
        END;
        IF status = 200 THEN
          i := 0; dot := 0;
          WHILE name[i] # 0X DO
            IF name[i] = "." THEN dot := i END;
            INC(i)
          END;
          IF (i-dot = 5) & (name[dot+1] = "h") & (name[dot+2] = "t") &
              (name[dot+3] = "m") & (name[dot+4] = "l") THEN
            Header(200, file.size, "text/html", "")
          ELSE Header(200, file.size, "text/plain", "")
          END;
          Flush;
          IF ~request.head THEN
            WHILE writing & (file.pos < file.size) DO
              IF ReadChunk() & ASCIIChunk() THEN Flush ELSE writing := FALSE END
            END
          END
        ELSE Error(status)
        END;
        Dir.Close(file)
      END
    END
  END ServeFile;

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

  PROCEDURE DisposeBody;
  BEGIN
    IF postFile.open THEN Dir.Close(postFile) END;
    IF ~postFile.open & (tempName[0] # 0X) THEN
      Dir.DeleteExact(tempName, O.Pause);
      IF (D.res = D.OK) OR (D.res = D.NotFound) THEN
        tempName[0] := 0X;
        D.Sync
      END
    END
  END DisposeBody;

  PROCEDURE CreateBody(): BOOLEAN;
    VAR candidate: Dir.Name; i, digit, serial, first: INTEGER; created: BOOLEAN;
  BEGIN
    DisposeBody; created := FALSE; first := bodySerial;
    IF ~postFile.open & (tempName[0] = 0X) THEN
      REPEAT
        candidate := "httpbody.00000000"; serial := bodySerial;
        FOR i := 16 TO 9 BY -1 DO
          digit := serial MOD 16; serial := serial DIV 16;
          IF digit < 10 THEN candidate[i] := CHR(ORD("0") + digit)
          ELSE candidate[i] := CHR(ORD("a") + digit - 10)
          END
        END;
        IF bodySerial = 7FFFFFFFH THEN bodySerial := 0 ELSE INC(bodySerial) END;
        Dir.Create(postFile, candidate)
      UNTIL (D.res # D.Exists) OR (bodySerial = first);
      created := D.res = D.OK;
      IF created THEN tempName := candidate END
    END
    RETURN created
  END CreateBody;

  PROCEDURE SaveBody(): INTEGER;
    VAR remaining, n, i, count, status: INTEGER;
  BEGIN
    status := 503;
    IF CreateBody() THEN
      status := 200; remaining := request.contentLength;
      deadline := Timers.Time() + Timeout;
      WHILE (remaining > 0) & (status = 200) DO
        n := 0;
        WHILE (n < LEN(output)) & (n < remaining) & InputReady() DO
          count := inputEnd - inputPos;
          IF count > LEN(output) - n THEN count := LEN(output) - n END;
          IF count > remaining - n THEN count := remaining - n END;
          FOR i := 0 TO count - 1 DO output[n+i] := input[inputPos+i] END;
          INC(inputPos, count); INC(n, count)
        END;
        outLen := n;
        IF (n = 0) OR ((n < LEN(output)) & (n < remaining)) THEN status := 400
        ELSIF ~ASCIIChunk() THEN status := 415
        ELSIF Dir.Write(postFile, output, n) # n THEN status := 503
        ELSIF D.res # D.OK THEN status := 503
        ELSE DEC(remaining, n); O.Pause
        END
      END;
      outLen := 0;
      IF status = 200 THEN
        Dir.Close(postFile);
        IF postFile.open THEN status := 503
        ELSE request.bodyFile := tempName
        END
      END
    END
    RETURN status
  END SaveBody;

  PROCEDURE Dispatch;
    VAR i, j, status: INTEGER; handler: Handler;
  BEGIN
    i := 0; handler := NIL;
    WHILE (i < routeCount) & (handler = NIL) DO
      j := 0;
      WHILE (routes[i].prefix[j] # 0X) & (routes[i].prefix[j] = request.path[j]) DO INC(j) END;
      IF routes[i].prefix[j] = 0X THEN handler := routes[i].handler END;
      INC(i)
    END;
    IF handler = NIL THEN handler := Command() END;
    IF handler # NIL THEN
      status := 200;
      IF request.post THEN status := SaveBody() END;
      IF status = 200 THEN
        handler;
        IF ~responded THEN Reply("") ELSE Flush END
      ELSE Error(status)
      END
    ELSIF request.post THEN Error(404)
    ELSE ServeFile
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
        IF status = 200 THEN Dispatch ELSIF status = 0 THEN Flush ELSE Error(status) END;
        IF request.post THEN DisposeBody; request.bodyFile[0] := 0X END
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
  filePrefix := "pub"; fileFilter := NIL; upgrade := NIL; bodyLimit := DefaultBodyLimit; routeCount := 0; bodySerial := 0;
  active := FALSE; owner := NIL; tempName[0] := 0X; Dir.Init(file); Dir.Init(postFile)
END HTTP.
