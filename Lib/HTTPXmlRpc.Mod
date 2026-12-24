MODULE HTTPXmlRpc;
  IMPORT HTTP, HTTPBody, MI := ModuleInfo, O := COberon, UTF8, DateTime, Base64Alphabet;

  CONST
    MaxBody* = 2048; MaxValues* = 48; MaxParams* = 16; MaxDepth* = 8;
    MaxBindings = 8;
    String* = 1; Int* = 2; Boolean* = 3; Double* = 4;
    Date* = 5; Binary* = 6; Array* = 7; Struct* = 8;
    ParseError* = -32700; NoMethod* = -32601; InternalError* = -32603;

    CallTag = "methodCall"; NameTag = "methodName"; ParamsTag = "params";
    ParamTag = "param"; ValueTag = "value"; MemberTag = "member"; DataTag = "data";
    StringTag = "string"; IntTag = "int"; I4Tag = "i4"; BooleanTag = "boolean";
    DoubleTag = "double"; DateTag = "dateTime.iso8601"; BinaryTag = "base64";
    ArrayTag = "array"; StructTag = "struct"; FieldTag = "name";
    Envelope = "<?xml version='1.0'?><methodResponse>";
    EndEnvelope = "</methodResponse>";
    Success = "<params><param>"; EndSuccess = "</param></params>";
    OpenString = "<value><string>"; CloseString = "</string></value>";
    FaultHead = "<fault><value><struct><member><name>faultCode</name><value><int>";
    FaultMiddle = "</int></value></member><member><name>faultString</name><value><string>";
    FaultTail = "</string></value></member></struct></value></fault>";

  TYPE
    Loader* = PROCEDURE(name: ARRAY OF CHAR; VAR module: MI.Module);
    Value* = RECORD
      kind*, first*, next*: BYTE;
      start*, length*, nameStart*, nameLength*: INTEGER;
      integer*: INTEGER
    END;
    Method* = ARRAY 64 OF CHAR;
    Params* = ARRAY MaxParams OF INTEGER;
    Values* = ARRAY MaxValues+1 OF Value;
    Body* = ARRAY MaxBody+1 OF CHAR;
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
    pos, length: INTEGER; good: BOOLEAN;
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

  PROCEDURE White(ch: CHAR): BOOLEAN;
  BEGIN RETURN (ch = " ") OR (ch = 09X) OR (ch = 0AX) OR (ch = 0DX)
  END White;

  PROCEDURE XMLChar(code: INTEGER): BOOLEAN;
  BEGIN
    RETURN (code = 9) OR (code = 10) OR (code = 13) OR
      (code >= 32) & (code <= 0D7FFH) OR (code >= 0E000H) & (code <= 0FFFDH) OR
      (code >= 10000H) & (code <= 10FFFFH)
  END XMLChar;

  PROCEDURE ValidUTF8(s: ARRAY OF CHAR; n: INTEGER): BOOLEAN;
    VAR decoder: UTF8.Decoder; i, code: INTEGER; ok: BOOLEAN;
  BEGIN
    UTF8.Init(decoder); i := 0; code := 0; ok := TRUE;
    WHILE (i < n) & ok DO
      code := UTF8.Feed(decoder, ORD(s[i]));
      ok := (code = UTF8.more) OR XMLChar(code); INC(i)
    END
    RETURN ok & (code # UTF8.more)
  END ValidUTF8;

  PROCEDURE StringLength(s: ARRAY OF CHAR): INTEGER;
    VAR n: INTEGER;
  BEGIN n := 0; WHILE s[n] # 0X DO INC(n) END
    RETURN n
  END StringLength;

  PROCEDURE Match(at: INTEGER; s: ARRAY OF CHAR): BOOLEAN;
    VAR i: INTEGER;
  BEGIN
    i := 0;
    WHILE (s[i] # 0X) & (at+i < length) & (text[at+i] = s[i]) DO INC(i) END
    RETURN s[i] = 0X
  END Match;

  PROCEDURE Take(s: ARRAY OF CHAR): BOOLEAN;
    VAR ok: BOOLEAN;
  BEGIN
    ok := good & Match(pos, s); IF ok THEN INC(pos, StringLength(s)) END
    RETURN ok
  END Take;

  PROCEDURE Space;
  BEGIN WHILE (pos < length) & White(text[pos]) DO INC(pos) END
  END Space;

  PROCEDURE Comment;
  BEGIN
    WHILE (pos < length) & ~Match(pos, "--") DO INC(pos) END;
    good := Take("-->")
  END Comment;

  PROCEDURE Skip;
  BEGIN
    Space;
    WHILE Take("<!--") DO Comment; Space END
  END Skip;

  PROCEDURE Opening(tag: ARRAY OF CHAR): BOOLEAN;
    VAR stop: INTEGER;
  BEGIN
    stop := pos + 1 + StringLength(tag);
    RETURN good & (stop < length) & (text[pos] = "<") & Match(pos+1, tag) &
      ((text[stop] = ">") OR (text[stop] = "/") OR White(text[stop]))
  END Opening;

  PROCEDURE Open(tag: ARRAY OF CHAR): BOOLEAN;
    VAR empty: BOOLEAN;
  BEGIN
    empty := FALSE;
    IF Opening(tag) THEN
      INC(pos, 1 + StringLength(tag)); Space;
      empty := Take("/>");
      IF ~empty THEN good := Take(">") END
    ELSE good := FALSE
    END
    RETURN empty
  END Open;

  PROCEDURE Container(tag: ARRAY OF CHAR);
    VAR empty: BOOLEAN;
  BEGIN empty := Open(tag); IF empty THEN good := FALSE END
  END Container;

  PROCEDURE Close(tag: ARRAY OF CHAR);
  BEGIN
    IF Take("</") & Take(tag) THEN Space; good := Take(">")
    ELSE good := FALSE
    END
  END Close;

  PROCEDURE Entity(): INTEGER;
    VAR base, n, code, d: INTEGER; ch: CHAR;
  BEGIN
    code := -1;
    IF Take("amp;") THEN code := 38
    ELSIF Take("lt;") THEN code := 60
    ELSIF Take("gt;") THEN code := 62
    ELSIF Take("quot;") THEN code := 34
    ELSIF Take("apos;") THEN code := 39
    ELSIF Take("#") THEN
      base := 10; IF Take("x") THEN base := 16 END;
      n := 0; code := 0;
      WHILE (pos < length) & (text[pos] # ";") & good DO
        ch := text[pos]; d := -1;
        IF Digit(ch) THEN d := ORD(ch)-ORD("0")
        ELSIF (ch >= "a") & (ch <= "f") THEN d := ORD(ch)-ORD("a")+10
        ELSIF (ch >= "A") & (ch <= "F") THEN d := ORD(ch)-ORD("A")+10
        END;
        good := (d >= 0) & (d < base) & (code <= (10FFFFH-d) DIV base);
        IF good THEN code := code*base+d; INC(n); INC(pos) END
      END;
      IF (n = 0) OR ~Take(";") THEN code := -1 END
    END;
    good := good & XMLChar(code)
    RETURN code
  END Entity;

  PROCEDURE PutCode(code: INTEGER; VAR w: INTEGER);
  BEGIN
    IF code >= 10000H THEN text[w] := CHR(0F0H+code DIV 40000H); INC(w) END;
    IF code >= 800H THEN
      IF code < 10000H THEN text[w] := CHR(0E0H+code DIV 1000H)
      ELSE text[w] := CHR(80H+code DIV 1000H MOD 64)
      END;
      INC(w)
    END;
    IF code >= 80H THEN
      IF code < 800H THEN text[w] := CHR(0C0H+code DIV 64)
      ELSE text[w] := CHR(80H+code DIV 64 MOD 64)
      END;
      INC(w); code := 80H + code MOD 64
    END;
    text[w] := CHR(code); INC(w)
  END PutCode;

  PROCEDURE CopyChar(VAR w: INTEGER);
    VAR ch: CHAR;
  BEGIN
    ch := text[pos]; INC(pos);
    IF ch = 0DX THEN
      IF (pos < length) & (text[pos] = 0AX) THEN INC(pos) END;
      ch := 0AX
    END;
    text[w] := ch; INC(w)
  END CopyChar;

  PROCEDURE Content(VAR start, count: INTEGER);
    VAR w, code: INTEGER; done: BOOLEAN;
  BEGIN
    start := pos; w := pos; done := FALSE;
    WHILE good & ~done & (pos < length) DO
      IF Take("&") THEN
        code := Entity(); IF good THEN PutCode(code, w) END
      ELSIF Take("<!--") THEN Comment
      ELSIF Take("<![CDATA[") THEN
        WHILE (pos < length) & ~Match(pos, "]]>") DO CopyChar(w) END;
        good := Take("]]>")
      ELSIF text[pos] = "<" THEN done := TRUE
      ELSIF Match(pos, "]]>") THEN good := FALSE
      ELSE CopyChar(w)
      END
    END;
    count := w-start
  END Content;

  PROCEDURE TextElement(tag: ARRAY OF CHAR; VAR start, count: INTEGER);
    VAR empty: BOOLEAN;
  BEGIN
    empty := Open(tag); start := pos; count := 0;
    IF good & ~empty THEN Content(start, count); Close(tag) END
  END TextElement;

  PROCEDURE IntegerValue(start, stop: INTEGER; VAR value: INTEGER): BOOLEAN;
    VAR i, d, limit: INTEGER; negative, ok: BOOLEAN;
  BEGIN
    i := start; negative := FALSE;
    IF i < stop THEN
      negative := text[i] = "-";
      IF negative OR (text[i] = "+") THEN INC(i) END
    END;
    ok := i < stop; value := 0; limit := 7;
    IF negative THEN limit := 8 END;
    WHILE (i < stop) & ok DO
      d := ORD(text[i])-ORD("0");
      ok := (d >= 0) & (d <= 9) & (value >= -214748364) &
        ((value > -214748364) OR (d <= limit));
      IF ok THEN value := value*10-d; INC(i) END
    END;
    IF ok & ~negative THEN value := -value END
    RETURN ok
  END IntegerValue;

  PROCEDURE Decimal(start, stop: INTEGER): BOOLEAN;
    VAR i, digits, exponent: INTEGER;
  BEGIN
    i := start; digits := 0;
    IF (i < stop) & ((text[i] = "-") OR (text[i] = "+")) THEN INC(i) END;
    WHILE (i < stop) & Digit(text[i]) DO INC(i); INC(digits) END;
    IF (i < stop) & (text[i] = ".") THEN
      INC(i);
      WHILE (i < stop) & Digit(text[i]) DO INC(i); INC(digits) END
    END;
    IF (i < stop) & ((text[i] = "E") OR (text[i] = "e")) THEN
      INC(i);
      IF (i < stop) & ((text[i] = "-") OR (text[i] = "+")) THEN INC(i) END;
      exponent := i;
      WHILE (i < stop) & Digit(text[i]) DO INC(i) END;
      IF exponent = i THEN digits := 0 END
    END
    RETURN (i = stop) & (digits > 0)
  END Decimal;

  PROCEDURE DateOK(start, n: INTEGER): BOOLEAN;
    VAR date: DateTime.Date; s: ARRAY 9 OF CHAR; i: INTEGER; ok: BOOLEAN;
  BEGIN
    ok := n = 17;
    IF ok THEN
      FOR i := 0 TO 7 DO s[i] := text[start+i] END;
      s[8] := 0X; ok := DateTime.ParseDate(s, date) & (text[start+8] = "T");
      FOR i := 9 TO 16 DO
        IF (i = 11) OR (i = 14) THEN ok := ok & (text[start+i] = ":")
        ELSE ok := ok & Digit(text[start+i])
        END
      END;
      ok := ok & (text[start+9] <= "2") &
        ((text[start+9] < "2") OR (text[start+10] <= "3")) &
        (text[start+12] <= "5") & (text[start+15] <= "5")
    END
    RETURN ok
  END DateOK;

  PROCEDURE Base64Text(start: INTEGER; VAR count: INTEGER): BOOLEAN;
    VAR i, stop, w, pad: INTEGER; ch: CHAR; ok: BOOLEAN;
  BEGIN
    stop := start+count; i := start; w := i; pad := 0; ok := TRUE;
    WHILE (i < stop) & ok DO
      ch := text[i]; INC(i);
      IF ~White(ch) THEN
        IF ch = "=" THEN INC(pad); ok := pad <= 2
        ELSE ok := (pad = 0) & (Base64Alphabet.Sextet(ch) >= 0)
        END;
        text[w] := ch; INC(w)
      END
    END;
    count := w-start; ok := ok & (count MOD 4 = 0);
    IF ok & (pad = 1) THEN ok := Base64Alphabet.Sextet(text[w-2]) MOD 4 = 0
    ELSIF ok & (pad = 2) THEN ok := Base64Alphabet.Sextet(text[w-3]) MOD 16 = 0
    END
    RETURN ok
  END Base64Text;

  PROCEDURE Scalar(tag: ARRAY OF CHAR; kind, v: INTEGER);
    VAR start, n, x: INTEGER;
  BEGIN
    TextElement(tag, start, n);
    IF good THEN
      x := 0;
      IF kind = Int THEN good := IntegerValue(start, start+n, x)
      ELSIF kind = Boolean THEN
        good := (n = 1) & ((text[start] = "0") OR (text[start] = "1"));
        IF good THEN x := ORD(text[start])-ORD("0") END
      ELSIF kind = Double THEN good := Decimal(start, start+n)
      ELSIF kind = Date THEN good := DateOK(start, n)
      ELSIF kind = Binary THEN good := Base64Text(start, n)
      END;
      values[v].kind := kind; values[v].start := start; values[v].length := n; values[v].integer := x
    END
  END Scalar;

  PROCEDURE ReadValue(depth: INTEGER): INTEGER;
    VAR v, child, tail, start, n, mark, nameStart, nameLength: INTEGER;
      empty, member: BOOLEAN;
  BEGIN
    v := 0;
    IF good & (depth <= MaxDepth) & (valueCount < MaxValues) THEN
      INC(valueCount); v := valueCount; CLEAR(values[v]);
      empty := Open(ValueTag);
      IF good THEN
        mark := pos;
        IF ~empty THEN Skip END;
        IF ~empty & (Opening(ArrayTag) OR Opening(StructTag)) THEN
          member := Opening(StructTag); tail := 0;
          IF member THEN values[v].kind := Struct; empty := Open(StructTag)
          ELSE
            values[v].kind := Array; Container(ArrayTag); Skip; empty := Open(DataTag)
          END;
          Skip;
          WHILE good & ~empty & ((member & Opening(MemberTag)) OR (~member & Opening(ValueTag))) DO
            IF member THEN Container(MemberTag); Skip; TextElement(FieldTag, nameStart, nameLength); Skip END;
            child := ReadValue(depth+1);
            IF good THEN
              IF member THEN
                values[child].nameStart := nameStart; values[child].nameLength := nameLength;
                Skip; Close(MemberTag)
              END;
              IF tail = 0 THEN values[v].first := child ELSE values[tail].next := child END;
              tail := child
            END;
            Skip
          END;
          IF member THEN
            IF ~empty THEN Close(StructTag) END
          ELSE
            IF ~empty THEN Close(DataTag) END;
            Skip; Close(ArrayTag)
          END;
          empty := FALSE; Skip
        ELSIF ~empty & Opening(StringTag) THEN Scalar(StringTag, String, v); Skip
        ELSIF ~empty & Opening(IntTag) THEN Scalar(IntTag, Int, v); Skip
        ELSIF ~empty & Opening(I4Tag) THEN Scalar(I4Tag, Int, v); Skip
        ELSIF ~empty & Opening(BooleanTag) THEN Scalar(BooleanTag, Boolean, v); Skip
        ELSIF ~empty & Opening(DoubleTag) THEN Scalar(DoubleTag, Double, v); Skip
        ELSIF ~empty & Opening(DateTag) THEN Scalar(DateTag, Date, v); Skip
        ELSIF ~empty & Opening(BinaryTag) THEN Scalar(BinaryTag, Binary, v); Skip
        ELSE
          pos := mark; start := pos; n := 0;
          IF ~empty THEN Content(start, n) END;
          values[v].kind := String; values[v].start := start; values[v].length := n
        END;
        IF ~empty THEN Close(ValueTag) END
      END
    ELSE good := FALSE
    END
    RETURN v
  END ReadValue;

  PROCEDURE SplitMethod(start, count: INTEGER);
    VAR i, n, stop: INTEGER;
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
  END SplitMethod;

  PROCEDURE Parse;
    VAR start, n, v: INTEGER; empty: BOOLEAN;
  BEGIN
    pos := 0; paramCount := 0; valueCount := 0; good := ValidUTF8(text, length);
    IF Take($EFBBBF00$) THEN END;
    IF Take("<?xml") THEN
      good := White(text[pos]);
      WHILE good & (pos < length) & ~Match(pos, "?>") DO INC(pos) END;
      good := Take("?>")
    END;
    Skip; Container(CallTag); Skip; TextElement(NameTag, start, n);
    IF good THEN SplitMethod(start, n) END;
    Skip;
    IF Opening(ParamsTag) THEN
      empty := Open(ParamsTag); Skip;
      WHILE ~empty & Opening(ParamTag) & (paramCount < MaxParams) DO
        Container(ParamTag); Skip; v := ReadValue(1); Skip; Close(ParamTag);
        IF good THEN params[paramCount] := v; INC(paramCount) END;
        Skip
      END;
      IF ~empty THEN Close(ParamsTag) END;
      Skip
    END;
    Close(CallTag); Skip; good := good & (pos = length)
  END Parse;

  PROCEDURE CopyText(start, n: INTEGER; VAR dest: ARRAY OF CHAR): BOOLEAN;
    VAR i: INTEGER;
  BEGIN
    IF n < LEN(dest) THEN
      FOR i := 0 TO n-1 DO dest[i] := text[start+i] END;
      dest[n] := 0X
    END
    RETURN n < LEN(dest)
  END CopyText;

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
      CopyText(values[v].start, values[v].length, dest)
  END ReadText;

  PROCEDURE ReadName*(v: INTEGER; VAR dest: ARRAY OF CHAR): BOOLEAN;
  BEGIN
    RETURN active & (v > 0) & (v <= valueCount) &
      (values[v].nameStart > 0) & CopyText(values[v].nameStart, values[v].nameLength, dest)
  END ReadName;

  PROCEDURE TextLength(s: ARRAY OF CHAR): INTEGER;
    VAR n: INTEGER;
  BEGIN
    n := 0;
    WHILE (n < LEN(s)) & (n <= MaxBody) & (s[n] # 0X) DO INC(n) END;
    IF (n >= LEN(s)) OR (n > MaxBody) OR ~ValidUTF8(s, n) THEN n := -1 END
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
    VAR status, i, b: INTEGER; proc: MI.Command; sent: BOOLEAN;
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
      owner := O.CurTask; answered := FALSE; Parse;
      IF ~good THEN sent := SendFault(ParseError, "Invalid XML-RPC request")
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
