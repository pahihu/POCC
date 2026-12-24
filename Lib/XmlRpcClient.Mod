MODULE XmlRpcClient;
  (*Synchronous XML-RPC over TCPNet, with caller-owned reply storage.*)
  IMPORT TCPNet, Timers, XmlRpc;

  CONST
    OK* = 0; Fault* = 1; Invalid* = 2; NetworkError* = 3;
    HTTPError* = 4; BadHTTP* = 5; TooLarge* = 6; BadXML* = 7;
    MaxBody* = XmlRpc.MaxBody; DefaultPath = "/rpc2";
    MaxHeaders = 4096; MaxLine = 512;
    CR = 0DX; LF = 0AX;
    CallHead = "<?xml version='1.0'?><methodCall><methodName>";
    OpenParams = "</methodName><params>"; CallTail = "</params></methodCall>";
    StringHead = "<param><value><string>"; StringTail = "</string></value></param>";

  TYPE
    Endpoint* = RECORD
      host: ARRAY 254 OF CHAR; path: ARRAY 513 OF CHAR; port: INTEGER
    END;
    ReplyInfo* = RECORD
      httpStatus*, netStatus*, root*, valueCount*, faultCode*, faultString*: INTEGER;
      received: INTEGER
    END;
    Reply* = RECORD
      httpStatus*, netStatus*, root*, valueCount*, faultCode*, faultString*: INTEGER;
      values*: XmlRpc.Values;
      text*: XmlRpc.Body
    END;
    Stream = RECORD
      conn: TCPNet.Connection;
      start, timeout, status, pos, count: INTEGER;
      buf: ARRAY 256 OF BYTE
    END;

  PROCEDURE Length(s: ARRAY OF CHAR; limit: INTEGER): INTEGER;
    VAR n: INTEGER;
  BEGIN
    n := 0;
    WHILE (n < LEN(s)) & (n <= limit) & (s[n] # 0X) DO INC(n) END;
    IF (n = LEN(s)) OR (n > limit) THEN n := -1 END
    RETURN n
  END Length;

  PROCEDURE AlphaNum(ch: CHAR): BOOLEAN;
  BEGIN
    RETURN (ch >= "A") & (ch <= "Z") OR (ch >= "a") & (ch <= "z") OR
      (ch >= "0") & (ch <= "9")
  END AlphaNum;

  PROCEDURE SetEndpoint*(VAR endpoint: Endpoint; host: ARRAY OF CHAR; port: INTEGER;
      path: ARRAY OF CHAR): BOOLEAN;
    VAR hostLen, pathLen, i: INTEGER; ch: CHAR; ok: BOOLEAN;
  BEGIN
    endpoint.port := 0;
    hostLen := Length(host, LEN(endpoint.host)-1); pathLen := Length(path, LEN(endpoint.path)-1);
    ok := (port > 0) & (port <= 65535) & (hostLen > 0) & (pathLen >= 0) &
      ((pathLen = 0) OR (path[0] = "/"));
    i := 0;
    WHILE ok & (i < hostLen) DO
      ch := host[i]; ok := AlphaNum(ch) OR (ch = ".") OR (ch = "-"); INC(i)
    END;
    i := 0;
    WHILE ok & (i < pathLen) DO
      ch := path[i]; ok := (ch > " ") & (ch < 7FX) & (ch # "#"); INC(i)
    END;
    IF ok THEN
      FOR i := 0 TO hostLen DO endpoint.host[i] := host[i] END;
      IF pathLen = 0 THEN endpoint.path := DefaultPath
      ELSE FOR i := 0 TO pathLen DO endpoint.path[i] := path[i] END
      END;
      endpoint.port := port
    END
    RETURN ok
  END SetEndpoint;

  PROCEDURE MethodOK(method: ARRAY OF CHAR; n: INTEGER): BOOLEAN;
    VAR i: INTEGER; ch: CHAR; ok: BOOLEAN;
  BEGIN
    i := 0; ok := n > 0;
    WHILE ok & (i < n) DO
      ch := method[i];
      ok := AlphaNum(ch) OR (ch = "_") OR (ch = ".") OR (ch = ":") OR (ch = "/");
      INC(i)
    END
    RETURN ok
  END MethodOK;

  PROCEDURE Escape(ch: CHAR; VAR encoded: ARRAY OF CHAR);
  BEGIN
    IF ch = "&" THEN encoded := "&amp;"
    ELSIF ch = "<" THEN encoded := "&lt;"
    ELSIF ch = ">" THEN encoded := "&gt;"
    ELSIF ch = CR THEN encoded := "&#13;"
    ELSE encoded[0] := ch; encoded[1] := 0X
    END
  END Escape;

  PROCEDURE Append(s: ARRAY OF CHAR; VAR dest: ARRAY OF CHAR; VAR pos: INTEGER);
    VAR i: INTEGER;
  BEGIN
    i := 0;
    WHILE (s[i] # 0X) & (pos < LEN(dest)-1) DO
      dest[pos] := s[i]; INC(pos); INC(i)
    END;
    IF s[i] # 0X THEN pos := LEN(dest) END
  END Append;

  PROCEDURE AppendString(s: ARRAY OF CHAR; VAR param: ARRAY OF CHAR; VAR pos: INTEGER);
    VAR i: INTEGER; encoded: ARRAY 6 OF CHAR;
  BEGIN
    i := 0;
    WHILE (s[i] # 0X) & (pos < LEN(param)) DO
      Escape(s[i], encoded); Append(encoded, param, pos); INC(i)
    END
  END AppendString;

  PROCEDURE FinishParam(VAR param: ARRAY OF CHAR; pos: INTEGER): BOOLEAN;
    VAR ok: BOOLEAN;
  BEGIN
    ok := (pos >= 0) & (pos < LEN(param)) & (pos <= MaxBody);
    IF LEN(param) > 0 THEN
      IF ok THEN param[pos] := 0X ELSE param[0] := 0X END
    END
    RETURN ok
  END FinishParam;

  PROCEDURE StringParam*(s: ARRAY OF CHAR; VAR param: ARRAY OF CHAR): BOOLEAN;
    (*Write one escaped <param> element. Use distinct input and output arrays.*)
    VAR n, pos: INTEGER;
  BEGIN
    n := Length(s, MaxBody); pos := -1;
    IF (n >= 0) & XmlRpc.ValidUTF8(s, n) THEN
      pos := 0;
      Append(StringHead, param, pos); AppendString(s, param, pos); Append(StringTail, param, pos)
    END
    RETURN FinishParam(param, pos)
  END StringParam;

  PROCEDURE StringMemberParam*(name, s: ARRAY OF CHAR; VAR param: ARRAY OF CHAR): BOOLEAN;
    (*Write one struct parameter with one string member. Use distinct arrays.*)
    VAR nameLen, n, pos: INTEGER;
  BEGIN
    nameLen := Length(name, MaxBody); n := Length(s, MaxBody); pos := -1;
    IF (nameLen > 0) & (n >= 0) & XmlRpc.ValidUTF8(name, nameLen) & XmlRpc.ValidUTF8(s, n) THEN
      pos := 0; Append("<param><value><struct><member><name>", param, pos);
      AppendString(name, param, pos); Append("</name><value><string>", param, pos);
      AppendString(s, param, pos); Append("</string></value></member></struct></value></param>", param, pos)
    END
    RETURN FinishParam(param, pos)
  END StringMemberParam;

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

  PROCEDURE SendCall(VAR io: Stream; endpoint: Endpoint; method, params: ARRAY OF CHAR; size: INTEGER);
    VAR digits: ARRAY 7 OF CHAR;
  BEGIN
    Write(io, "POST "); Write(io, endpoint.path); Write(io, " HTTP/1.0");
    Write(io, $0D0A486F73743A2000$); (* CR LF Host: *)
    Write(io, endpoint.host);
    IF endpoint.port # 80 THEN Number(endpoint.port, digits); Write(io, ":"); Write(io, digits) END;
    Write(io, $0D0A00$); Write(io, "User-Agent: POCC-XmlRpcClient"); Write(io, $0D0A00$);
    Write(io, "Connection: close"); Write(io, $0D0A00$);
    Write(io, "Content-Type: text/xml"); Write(io, $0D0A00$);
    Number(size, digits); Write(io, "Content-Length: "); Write(io, digits); Write(io, $0D0A0D0A00$);
    Write(io, CallHead); Write(io, method); Write(io, OpenParams);
    Write(io, params); Write(io, CallTail); Flush(io)
  END SendCall;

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

  PROCEDURE ReceiveBody(VAR io: Stream; VAR body: ARRAY OF CHAR; VAR httpStatus, received: INTEGER): INTEGER;
    VAR line: ARRAY MaxLine+1 OF CHAR;
      budget, n, index, size, b, result: INTEGER;
  BEGIN
    received := 0; budget := MaxHeaders; size := -1; result := OK;
    n := ReadLine(io, line, budget); httpStatus := ReadStatus(line, n);
    IF httpStatus = 0 THEN result := BadHTTP
    ELSIF httpStatus # 200 THEN result := HTTPError
    END;
    WHILE (result = OK) & (n # 0) DO
      n := ReadLine(io, line, budget);
      IF n < 0 THEN result := BadHTTP
      ELSIF n > 0 THEN
        index := HeaderName(line);
        IF index < 0 THEN result := BadHTTP
        ELSIF line = "content-length" THEN
          IF size >= 0 THEN result := BadHTTP
          ELSE size := BodySize(line, index, LEN(body)-1); IF size < 0 THEN result := BadHTTP END
          END
        ELSIF (line = "transfer-encoding") OR (line = "content-encoding") THEN result := BadHTTP
        END
      END
    END;
    IF result = OK THEN
      IF size < 0 THEN result := BadHTTP
      ELSIF size >= LEN(body) THEN result := TooLarge
      ELSE
        WHILE (received < size) & (io.status = TCPNet.OK) DO
          b := Read(io);
          IF b >= 0 THEN body[received] := CHR(b); INC(received) END
        END;
        body[received] := 0X
      END
    END;
    IF io.status # TCPNet.OK THEN result := NetworkError END
    RETURN result
  END ReceiveBody;

  PROCEDURE ReadText*(reply: Reply; value: INTEGER; VAR dest: ARRAY OF CHAR): BOOLEAN;
  BEGIN
    RETURN (value > 0) & (value <= reply.valueCount) &
      (reply.values[value].kind # XmlRpc.Array) & (reply.values[value].kind # XmlRpc.Struct) &
      XmlRpc.CopyText(reply.text, reply.values[value].start, reply.values[value].length, dest)
  END ReadText;

  PROCEDURE ReadName*(reply: Reply; value: INTEGER; VAR dest: ARRAY OF CHAR): BOOLEAN;
  BEGIN
    RETURN (value > 0) & (value <= reply.valueCount) & (reply.values[value].nameStart > 0) &
      XmlRpc.CopyText(reply.text, reply.values[value].nameStart, reply.values[value].nameLength, dest)
  END ReadName;

  PROCEDURE ReadFault(text: ARRAY OF CHAR; values: ARRAY OF XmlRpc.Value;
      VAR info: ReplyInfo): BOOLEAN;
    VAR name: ARRAY 12 OF CHAR; child: INTEGER; ok, code: BOOLEAN;
  BEGIN
    ok := values[info.root].kind = XmlRpc.Struct;
    child := values[info.root].first; code := FALSE;
    WHILE ok & (child # 0) DO
      ok := (values[child].nameStart > 0) & XmlRpc.CopyText(text, values[child].nameStart, values[child].nameLength, name);
      IF ok THEN
        IF (name = "faultCode") & ~code & (values[child].kind = XmlRpc.Int) THEN
          info.faultCode := values[child].integer; code := TRUE
        ELSIF (name = "faultString") & (info.faultString = 0) & (values[child].kind = XmlRpc.String) THEN
          info.faultString := child
        ELSE ok := FALSE
        END
      END;
      child := values[child].next
    END
    RETURN ok & code & (info.faultString # 0)
  END ReadFault;

  PROCEDURE Exchange(endpoint: Endpoint; method, params: ARRAY OF CHAR; timeout: INTEGER;
      VAR body: ARRAY OF CHAR; VAR info: ReplyInfo): INTEGER;
    VAR io: Stream; methodLen, size, result, closed: INTEGER;
  BEGIN
    CLEAR(info); info.netStatus := TCPNet.OK;
    IF LEN(body) > 0 THEN body[0] := 0X END;
    methodLen := Length(method, 63);
    size := Length(params, MaxBody); result := Invalid;
    IF (LEN(body) > 1) & (LEN(body) <= 65537) & (endpoint.port > 0) & (timeout > 0) &
        (size >= 0) & MethodOK(method, methodLen) & XmlRpc.ValidUTF8(params, size) THEN
      size := size + methodLen + Length(CallHead, MaxBody) + Length(OpenParams, MaxBody) + Length(CallTail, MaxBody);
      IF size <= MaxBody THEN
        io.start := Timers.Time(); io.timeout := timeout; io.count := 0; io.pos := 0;
        io.status := TCPNet.Open(endpoint.host, endpoint.port, timeout, io.conn); result := NetworkError;
        IF io.status = TCPNet.OK THEN
          SendCall(io, endpoint, method, params, size);
          IF io.status = TCPNet.OK THEN result := ReceiveBody(io, body, info.httpStatus, info.received) END;
          closed := TCPNet.Close(io.conn, 1000);
          IF (result = OK) & (closed # TCPNet.OK) THEN io.status := closed; result := NetworkError END
        END;
        info.netStatus := io.status
      ELSE result := TooLarge
      END
    END
    RETURN result
  END Exchange;

  PROCEDURE Decode(VAR body: ARRAY OF CHAR;
      VAR values: ARRAY OF XmlRpc.Value; VAR info: ReplyInfo): INTEGER;
    VAR fault: BOOLEAN; result: INTEGER;
  BEGIN
    result := OK;
    IF ~XmlRpc.ParseReplyBuffered(body, info.received, values, info.valueCount, info.root, fault) THEN
      result := BadXML
    ELSIF fault THEN
      IF ReadFault(body, values, info) THEN result := Fault
      ELSE
        info.root := 0; info.valueCount := 0; info.faultCode := 0; info.faultString := 0;
        result := BadXML
      END
    END
    RETURN result
  END Decode;

  PROCEDURE CallBuffered*(endpoint: Endpoint; method: ARRAY OF CHAR; timeout: INTEGER;
      VAR body: ARRAY OF CHAR; VAR values: ARRAY OF XmlRpc.Value; VAR info: ReplyInfo): INTEGER;
    (*Call a parameterless method with caller-sized reply buffers. The body
      reserves one byte for 0X. Index zero in values is reserved.*)
    VAR status: INTEGER;
  BEGIN
    CLEAR(info); status := Invalid;
    IF LEN(values) > 1 THEN
      status := Exchange(endpoint, method, "", timeout, body, info);
      IF status = OK THEN status := Decode(body, values, info) END
    END
    RETURN status
  END CallBuffered;

  PROCEDURE Call*(endpoint: Endpoint; method, params: ARRAY OF CHAR;
      timeout: INTEGER; VAR reply: Reply): INTEGER;
    (*params is a terminated sequence of serialized <param> elements, or "".*)
    VAR info: ReplyInfo; status: INTEGER;
  BEGIN
    status := Exchange(endpoint, method, params, timeout, reply.text, info);
    IF status = OK THEN status := Decode(reply.text, reply.values, info) END;
    reply.httpStatus := info.httpStatus; reply.netStatus := info.netStatus;
    reply.root := info.root; reply.valueCount := info.valueCount;
    reply.faultCode := info.faultCode; reply.faultString := info.faultString
    RETURN status
  END Call;
END XmlRpcClient.
