MODULE HTTPXmlRpc;
  IMPORT HTTP, HTTPBody, MI := ModuleInfo, O := COberon, XmlRpc;

  CONST
    MaxBody* = XmlRpc.MaxBody; MaxValues* = XmlRpc.MaxValues;
    MaxParams* = XmlRpc.MaxParams; MaxDepth* = XmlRpc.MaxDepth;
    MaxBindings = 8;
    String* = XmlRpc.String; Int* = XmlRpc.Int; Boolean* = XmlRpc.Boolean; Double* = XmlRpc.Double;
    Date* = XmlRpc.Date; Binary* = XmlRpc.Binary; Array* = XmlRpc.Array; Struct* = XmlRpc.Struct;
    ParseError* = -32700; NoMethod* = -32601; InternalError* = -32603;

    Envelope = "<?xml version='1.0'?><methodResponse>";
    EndEnvelope = "</methodResponse>";
    Success = "<params><param>"; EndSuccess = "</param></params>";
    OpenString = "<value><string>"; CloseString = "</string></value>";
    FaultHead = "<fault><value><struct><member><name>faultCode</name><value><int>";
    FaultMiddle = "</int></value></member><member><name>faultString</name><value><string>";
    FaultTail = "</string></value></member></struct></value></fault>";

  TYPE
    Loader* = PROCEDURE(name: ARRAY OF CHAR; VAR module: MI.Module);
    Value* = XmlRpc.Value;
    Method* = ARRAY 64 OF CHAR;
    Params* = XmlRpc.Params;
    Values* = XmlRpc.Values;
    Body* = XmlRpc.Body;
    Binding = RECORD prefix: MI.ModuleName; target: INTEGER END;
    Target = RECORD name: MI.ModuleName; module: MI.Module END;

  VAR
    active*: BOOLEAN;
    methodName*: Method;
    paramCount*, valueCount*: INTEGER;
    params*: Params;
    values*: Values;
    text*: Body;

    loader: Loader; registered, answered: BOOLEAN;
    bindings: ARRAY MaxBindings OF Binding; bound: INTEGER;
    targets: ARRAY MaxBindings OF Target; targetCount: INTEGER;
    owner: O.Task;
    prefix, command: MI.ModuleName;

  PROCEDURE Letter(ch: CHAR): BOOLEAN;
  BEGIN RETURN (ch >= "A") & (ch <= "Z") OR (ch >= "a") & (ch <= "z")
  END Letter;

  PROCEDURE Digit(ch: CHAR): BOOLEAN;
  BEGIN RETURN (ch >= "0") & (ch <= "9")
  END Digit;

  PROCEDURE Identifier(ch: CHAR): BOOLEAN;
  BEGIN RETURN Letter(ch) OR Digit(ch) OR (ch = "_")
  END Identifier;

  PROCEDURE NameOK(name: ARRAY OF CHAR): BOOLEAN;
    VAR n: INTEGER;
  BEGIN
    n := 0;
    IF (LEN(name) > 0) & Letter(name[0]) THEN
      n := 1;
      WHILE (n < LEN(name)) & (n < LEN(prefix)) & Identifier(name[n]) DO INC(n) END
    END
    RETURN (n > 0) & (n < LEN(name)) & (n < LEN(prefix)) & (name[n] = 0X)
  END NameOK;

  PROCEDURE CopyName(source: ARRAY OF CHAR; VAR dest: MI.ModuleName);
    VAR i: INTEGER;
  BEGIN
    i := 0;
    WHILE source[i] # 0X DO dest[i] := source[i]; INC(i) END;
    dest[i] := 0X
  END CopyName;

  PROCEDURE Allow*(name, module: ARRAY OF CHAR): BOOLEAN;
    VAR ok: BOOLEAN; i: INTEGER;
  BEGIN
    ok := registered & (owner = NIL) & (bound < LEN(bindings)) & NameOK(name) & NameOK(module);
    IF ok THEN
      i := 0;
      WHILE (i < targetCount) & (targets[i].name # module) DO INC(i) END;
      IF i = targetCount THEN
        CopyName(module, targets[i].name); targets[i].module := NIL; INC(targetCount)
      END;
      CopyName(name, bindings[bound].prefix); bindings[bound].target := i; INC(bound)
    END
    RETURN ok
  END Allow;

  PROCEDURE StringLength(s: ARRAY OF CHAR): INTEGER;
    VAR n: INTEGER;
  BEGIN n := 0; WHILE s[n] # 0X DO INC(n) END
    RETURN n
  END StringLength;

  PROCEDURE SplitMethod(start, count: INTEGER): BOOLEAN;
    VAR i, n, stop: INTEGER; good: BOOLEAN;
  BEGIN
    i := start; stop := start+count; n := 0;
    WHILE (i < stop) & (n < LEN(prefix)-1) & Identifier(text[i]) DO
      prefix[n] := text[i]; INC(i); INC(n)
    END;
    prefix[n] := 0X; good := (i < stop) & (text[i] = ".") & NameOK(prefix);
    IF good THEN
      INC(i); n := 0;
      WHILE (i < stop) & (n < LEN(command)-1) & Identifier(text[i]) DO
        command[n] := text[i]; INC(i); INC(n)
      END;
      command[n] := 0X; good := (i = stop) & NameOK(command)
    END;
    IF good THEN
      FOR i := 0 TO count-1 DO methodName[i] := text[start+i] END;
      methodName[count] := 0X
    END
    RETURN good
  END SplitMethod;

  PROCEDURE Param*(index: INTEGER): INTEGER;
    VAR v: INTEGER;
  BEGIN
    v := 0;
    IF active & (index >= 0) & (index < paramCount) THEN v := params[index] END
    RETURN v
  END Param;

  PROCEDURE ReadText*(v: INTEGER; VAR dest: ARRAY OF CHAR): BOOLEAN;
  BEGIN
    RETURN active & (v > 0) & (v <= valueCount) &
      (values[v].kind # Array) & (values[v].kind # Struct) &
      XmlRpc.CopyText(text, values[v].start, values[v].length, dest)
  END ReadText;

  PROCEDURE ReadName*(v: INTEGER; VAR dest: ARRAY OF CHAR): BOOLEAN;
  BEGIN
    RETURN active & (v > 0) & (v <= valueCount) &
      (values[v].nameStart > 0) & XmlRpc.CopyText(text, values[v].nameStart, values[v].nameLength, dest)
  END ReadName;

  PROCEDURE TextLength(s: ARRAY OF CHAR): INTEGER;
    VAR n: INTEGER;
  BEGIN
    n := 0;
    WHILE (n < LEN(s)) & (n <= MaxBody) & (s[n] # 0X) DO INC(n) END;
    IF (n >= LEN(s)) OR (n > MaxBody) OR ~XmlRpc.ValidUTF8(s, n) THEN n := -1 END
    RETURN n
  END TextLength;

  PROCEDURE EscapedLength(s: ARRAY OF CHAR; count: INTEGER): INTEGER;
    VAR i, n: INTEGER; ch: CHAR;
  BEGIN
    n := count;
    FOR i := 0 TO count-1 DO
      ch := s[i];
      IF ch = "&" THEN INC(n, 4)
      ELSIF (ch = "<") OR (ch = ">") THEN INC(n, 3)
      ELSIF ch = 0DX THEN INC(n, 4)
      END
    END
    RETURN n
  END EscapedLength;

  PROCEDURE WriteEscaped(s: ARRAY OF CHAR; count: INTEGER);
    VAR i: INTEGER; ch: CHAR; one: ARRAY 2 OF CHAR;
  BEGIN
    one[1] := 0X;
    FOR i := 0 TO count-1 DO
      ch := s[i];
      IF ch = "&" THEN HTTP.WriteHTML("&amp;")
      ELSIF ch = "<" THEN HTTP.WriteHTML("&lt;")
      ELSIF ch = ">" THEN HTTP.WriteHTML("&gt;")
      ELSIF ch = 0DX THEN HTTP.WriteHTML("&#13;")
      ELSE one[0] := ch; HTTP.WriteHTML(one)
      END
    END
  END WriteEscaped;

  PROCEDURE StartReply(n: INTEGER): BOOLEAN;
    VAR ok: BOOLEAN;
  BEGIN
    ok := ~answered & (owner # NIL) & (owner = O.CurTask);
    IF ok THEN
      answered := TRUE;
      ok := HTTP.BeginResponse(StringLength(Envelope)+n+StringLength(EndEnvelope), "text/xml");
      IF ok THEN HTTP.WriteHTML(Envelope) END
    END
    RETURN ok
  END StartReply;

  PROCEDURE Respond*(value: ARRAY OF CHAR): BOOLEAN;
    (*The command supplies one serialized XML-RPC <value> element.*)
    VAR n: INTEGER; ok: BOOLEAN;
  BEGIN
    n := TextLength(value);
    ok := active & (n > 0) & StartReply(StringLength(Success)+n+StringLength(EndSuccess));
    IF ok THEN
      HTTP.WriteHTML(Success); HTTP.WriteHTML(value);
      HTTP.WriteHTML(EndSuccess); HTTP.WriteHTML(EndEnvelope)
    END
    RETURN ok
  END Respond;

  PROCEDURE RespondString*(value: ARRAY OF CHAR): BOOLEAN;
    VAR n: INTEGER; ok: BOOLEAN;
  BEGIN
    n := TextLength(value);
    ok := active & (n >= 0) &
      StartReply(StringLength(Success)+StringLength(OpenString)+
                 EscapedLength(value, n)+StringLength(CloseString)+StringLength(EndSuccess));
    IF ok THEN
      HTTP.WriteHTML(Success); HTTP.WriteHTML(OpenString);
      WriteEscaped(value, n); HTTP.WriteHTML(CloseString);
      HTTP.WriteHTML(EndSuccess); HTTP.WriteHTML(EndEnvelope)
    END
    RETURN ok
  END RespondString;

  PROCEDURE Number(value: INTEGER; VAR s: ARRAY OF CHAR);
    VAR i, j, q: INTEGER; negative: BOOLEAN;
  BEGIN
    negative := value < 0; IF ~negative THEN value := -value END;
    i := LEN(s)-1; s[i] := 0X;
    REPEAT
      q := (value+9) DIV 10; DEC(i);
      s[i] := CHR(ORD("0") + (q*10-value)); value := q
    UNTIL value = 0;
    IF negative THEN DEC(i); s[i] := "-" END;
    j := 0;
    WHILE s[i] # 0X DO s[j] := s[i]; INC(i); INC(j) END;
    s[j] := 0X
  END Number;

  PROCEDURE SendFault(code: INTEGER; message: ARRAY OF CHAR): BOOLEAN;
    VAR digits: ARRAY 12 OF CHAR; n: INTEGER; ok: BOOLEAN;
  BEGIN
    n := TextLength(message);
    ok := (n >= 0) & (code >= -2147483647-1) & (code <= 2147483647);
    IF ok THEN
      Number(code, digits);
      ok := StartReply(StringLength(FaultHead)+StringLength(digits)+
        StringLength(FaultMiddle)+EscapedLength(message, n)+StringLength(FaultTail))
    END;
    IF ok THEN
      HTTP.WriteHTML(FaultHead); HTTP.WriteHTML(digits); HTTP.WriteHTML(FaultMiddle);
      WriteEscaped(message, n); HTTP.WriteHTML(FaultTail); HTTP.WriteHTML(EndEnvelope)
    END
    RETURN ok
  END SendFault;

  PROCEDURE Fault*(code: INTEGER; message: ARRAY OF CHAR): BOOLEAN;
  BEGIN RETURN active & SendFault(code, message)
  END Fault;

  PROCEDURE Find(): MI.Command;
    VAR i, target: INTEGER; module: MI.Module; proc: MI.Command;
  BEGIN
    proc := NIL; i := 0;
    WHILE (i < bound) & (proc = NIL) DO
      IF bindings[i].prefix = prefix THEN
        target := bindings[i].target; module := targets[target].module;
        IF module = NIL THEN
          module := MI.Find(targets[target].name);
          IF (module = NIL) & (loader # NIL) THEN loader(targets[target].name, module) END;
          IF module # NIL THEN targets[target].module := module END
        END;
        proc := MI.FindCommand(module, command)
      END;
      INC(i)
    END
    RETURN proc
  END Find;

  PROCEDURE Handle;
    VAR status, i, b, length, start, count: INTEGER; proc: MI.Command; sent: BOOLEAN;
  BEGIN
    status := HTTPBody.ReadHeaders(MaxBody, TRUE, length);
    IF status = 200 THEN
      HTTP.SetReadTimeout(HTTP.Timeout); i := 0;
      WHILE (i < length) & (status = 200) DO
        b := HTTP.ReadByte();
        IF b < 0 THEN status := 400 ELSE text[i] := CHR(b); INC(i) END
      END;
      text[i] := 0X
    END;
    IF status # 200 THEN HTTP.Error(status)
    ELSE
      owner := O.CurTask; answered := FALSE;
      IF ~XmlRpc.ParseCall(text, length, start, count, params, paramCount, values, valueCount) OR
          ~SplitMethod(start, count) THEN sent := SendFault(ParseError, "Invalid XML-RPC request")
      ELSE
        proc := Find();
        IF proc = NIL THEN sent := SendFault(NoMethod, "Unknown method")
        ELSE
          active := TRUE; proc; active := FALSE;
          IF ~answered THEN sent := SendFault(InternalError, "Command did not send a response") END
        END
      END;
      owner := NIL; paramCount := 0; valueCount := 0; methodName[0] := 0X; text[0] := 0X
    END
  END Handle;

  PROCEDURE Route(): BOOLEAN;
    VAR match: BOOLEAN;
  BEGIN
    match := HTTP.request.path = "/rpc2";
    IF match THEN Handle END
    RETURN match
  END Route;

  PROCEDURE Init*(load: Loader): BOOLEAN;
    VAR ok: BOOLEAN;
  BEGIN
    ok := ~registered;
    IF ok THEN
      loader := load; HTTP.SetPostRoute(Route); registered := TRUE
    END
    RETURN ok
  END Init;

BEGIN
  registered := FALSE; active := FALSE; owner := NIL; bound := 0; targetCount := 0;
  paramCount := 0; valueCount := 0; methodName[0] := 0X; text[0] := 0X
END HTTPXmlRpc.
