MODULE XmlRpc;
  IMPORT UTF8, Calendar, Base64Alphabet;

  CONST
    MaxBody* = 2048; MaxValues* = 48; MaxParams* = 16; MaxDepth* = 8;
    String* = 1; Int* = 2; Boolean* = 3; Double* = 4;
    Date* = 5; Binary* = 6; Array* = 7; Struct* = 8;

    CallTag = "methodCall"; NameTag = "methodName"; ParamsTag = "params";
    ParamTag = "param"; ValueTag = "value"; MemberTag = "member"; DataTag = "data";
    StringTag = "string"; IntTag = "int"; I4Tag = "i4"; BooleanTag = "boolean";
    DoubleTag = "double"; DateTag = "dateTime.iso8601"; BinaryTag = "base64";
    ArrayTag = "array"; StructTag = "struct"; FieldTag = "name";
    ResponseTag = "methodResponse"; FaultTag = "fault";

  TYPE
    Value* = RECORD
      kind*, first*, next*: BYTE;
      start*, length*, nameStart*, nameLength*: INTEGER;
      integer*: INTEGER
    END;
    Params* = ARRAY MaxParams OF INTEGER;
    Values* = ARRAY MaxValues+1 OF Value;
    Body* = ARRAY MaxBody+1 OF CHAR;

  (*A parse is synchronous. No procedure here transfers to another task.*)
  VAR pos, limit, nodes: INTEGER; good: BOOLEAN;

  PROCEDURE Digit(ch: CHAR): BOOLEAN;
  BEGIN RETURN (ch >= "0") & (ch <= "9")
  END Digit;

  PROCEDURE White(ch: CHAR): BOOLEAN;
  BEGIN RETURN (ch = " ") OR (ch = 09X) OR (ch = 0AX) OR (ch = 0DX)
  END White;

  PROCEDURE XMLChar(code: INTEGER): BOOLEAN;
  BEGIN
    RETURN (code = 9) OR (code = 10) OR (code = 13) OR
      (code >= 32) & (code <= 0D7FFH) OR (code >= 0E000H) & (code <= 0FFFDH) OR
      (code >= 10000H) & (code <= 10FFFFH)
  END XMLChar;

  PROCEDURE ValidUTF8*(s: ARRAY OF CHAR; n: INTEGER): BOOLEAN;
    VAR decoder: UTF8.Decoder; i, code: INTEGER; ok: BOOLEAN;
  BEGIN
    UTF8.Init(decoder); i := 0; code := 0; ok := (n >= 0) & (n <= LEN(s));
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

  PROCEDURE Match(text: ARRAY OF CHAR; at: INTEGER; s: ARRAY OF CHAR): BOOLEAN;
    VAR i: INTEGER;
  BEGIN
    i := 0;
    WHILE (s[i] # 0X) & (at+i < limit) & (text[at+i] = s[i]) DO INC(i) END
    RETURN s[i] = 0X
  END Match;

  PROCEDURE Take(text: ARRAY OF CHAR; s: ARRAY OF CHAR): BOOLEAN;
    VAR ok: BOOLEAN;
  BEGIN
    ok := good & Match(text, pos, s); IF ok THEN INC(pos, StringLength(s)) END
    RETURN ok
  END Take;

  PROCEDURE Space(text: ARRAY OF CHAR);
  BEGIN WHILE (pos < limit) & White(text[pos]) DO INC(pos) END
  END Space;

  PROCEDURE Comment(text: ARRAY OF CHAR);
  BEGIN
    WHILE (pos < limit) & ~Match(text, pos, "--") DO INC(pos) END;
    good := Take(text, "-->")
  END Comment;

  PROCEDURE Skip(text: ARRAY OF CHAR);
  BEGIN
    Space(text);
    WHILE Take(text, "<!--") DO Comment(text); Space(text) END
  END Skip;

  PROCEDURE Opening(text: ARRAY OF CHAR; tag: ARRAY OF CHAR): BOOLEAN;
    VAR stop: INTEGER;
  BEGIN
    stop := pos + 1 + StringLength(tag);
    RETURN good & (stop < limit) & (text[pos] = "<") & Match(text, pos+1, tag) &
      ((text[stop] = ">") OR (text[stop] = "/") OR White(text[stop]))
  END Opening;

  PROCEDURE Open(text: ARRAY OF CHAR; tag: ARRAY OF CHAR): BOOLEAN;
    VAR empty: BOOLEAN;
  BEGIN
    empty := FALSE;
    IF Opening(text, tag) THEN
      INC(pos, 1 + StringLength(tag)); Space(text);
      empty := Take(text, "/>");
      IF ~empty THEN good := Take(text, ">") END
    ELSE good := FALSE
    END
    RETURN empty
  END Open;

  PROCEDURE Container(text: ARRAY OF CHAR; tag: ARRAY OF CHAR);
    VAR empty: BOOLEAN;
  BEGIN empty := Open(text, tag); IF empty THEN good := FALSE END
  END Container;

  PROCEDURE Close(text: ARRAY OF CHAR; tag: ARRAY OF CHAR);
  BEGIN
    IF Take(text, "</") & Take(text, tag) THEN Space(text); good := Take(text, ">")
    ELSE good := FALSE
    END
  END Close;

  PROCEDURE Entity(text: ARRAY OF CHAR): INTEGER;
    VAR base, n, code, d: INTEGER; ch: CHAR;
  BEGIN
    code := -1;
    IF Take(text, "amp;") THEN code := 38
    ELSIF Take(text, "lt;") THEN code := 60
    ELSIF Take(text, "gt;") THEN code := 62
    ELSIF Take(text, "quot;") THEN code := 34
    ELSIF Take(text, "apos;") THEN code := 39
    ELSIF Take(text, "#") THEN
      base := 10; IF Take(text, "x") THEN base := 16 END;
      n := 0; code := 0;
      WHILE (pos < limit) & (text[pos] # ";") & good DO
        ch := text[pos]; d := -1;
        IF Digit(ch) THEN d := ORD(ch)-ORD("0")
        ELSIF (ch >= "a") & (ch <= "f") THEN d := ORD(ch)-ORD("a")+10
        ELSIF (ch >= "A") & (ch <= "F") THEN d := ORD(ch)-ORD("A")+10
        END;
        good := (d >= 0) & (d < base) & (code <= (10FFFFH-d) DIV base);
        IF good THEN code := code*base+d; INC(n); INC(pos) END
      END;
      IF (n = 0) OR ~Take(text, ";") THEN code := -1 END
    END;
    good := good & XMLChar(code)
    RETURN code
  END Entity;

  PROCEDURE PutCode(VAR text: ARRAY OF CHAR; code: INTEGER; VAR w: INTEGER);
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

  PROCEDURE CopyChar(VAR text: ARRAY OF CHAR; VAR w: INTEGER);
    VAR ch: CHAR;
  BEGIN
    ch := text[pos]; INC(pos);
    IF ch = 0DX THEN
      IF (pos < limit) & (text[pos] = 0AX) THEN INC(pos) END;
      ch := 0AX
    END;
    text[w] := ch; INC(w)
  END CopyChar;

  PROCEDURE Content(VAR text: ARRAY OF CHAR; VAR start, count: INTEGER);
    VAR w, code: INTEGER; done: BOOLEAN;
  BEGIN
    start := pos; w := pos; done := FALSE;
    WHILE good & ~done & (pos < limit) DO
      IF Take(text, "&") THEN
        code := Entity(text); IF good THEN PutCode(text, code, w) END
      ELSIF Take(text, "<!--") THEN Comment(text)
      ELSIF Take(text, "<![CDATA[") THEN
        WHILE (pos < limit) & ~Match(text, pos, "]]>") DO CopyChar(text, w) END;
        good := Take(text, "]]>")
      ELSIF text[pos] = "<" THEN done := TRUE
      ELSIF Match(text, pos, "]]>") THEN good := FALSE
      ELSE CopyChar(text, w)
      END
    END;
    count := w-start
  END Content;

  PROCEDURE TextElement(VAR text: ARRAY OF CHAR; tag: ARRAY OF CHAR; VAR start, count: INTEGER);
    VAR empty: BOOLEAN;
  BEGIN
    empty := Open(text, tag); start := pos; count := 0;
    IF good & ~empty THEN Content(text, start, count); Close(text, tag) END
  END TextElement;

  PROCEDURE IntegerValue(text: ARRAY OF CHAR; start, stop: INTEGER; VAR value: INTEGER): BOOLEAN;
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

  PROCEDURE Decimal(text: ARRAY OF CHAR; start, stop: INTEGER): BOOLEAN;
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

  PROCEDURE DateOK(text: ARRAY OF CHAR; start, n: INTEGER): BOOLEAN;
    VAR s: ARRAY 9 OF CHAR; i, year, month, day: INTEGER; ok: BOOLEAN;
  BEGIN
    ok := n = 17;
    IF ok THEN
      FOR i := 0 TO 7 DO s[i] := text[start+i] END;
      s[8] := 0X; ok := Calendar.ParseDate(s, year, month, day) & (text[start+8] = "T");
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

  PROCEDURE Base64Text(VAR text: ARRAY OF CHAR; start: INTEGER; VAR count: INTEGER): BOOLEAN;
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

  PROCEDURE Scalar(VAR text: ARRAY OF CHAR; VAR values: ARRAY OF Value; tag: ARRAY OF CHAR; kind, v: INTEGER);
    VAR start, n, x: INTEGER;
  BEGIN
    TextElement(text, tag, start, n);
    IF good THEN
      x := 0;
      IF kind = Int THEN good := IntegerValue(text, start, start+n, x)
      ELSIF kind = Boolean THEN
        good := (n = 1) & ((text[start] = "0") OR (text[start] = "1"));
        IF good THEN x := ORD(text[start])-ORD("0") END
      ELSIF kind = Double THEN good := Decimal(text, start, start+n)
      ELSIF kind = Date THEN good := DateOK(text, start, n)
      ELSIF kind = Binary THEN good := Base64Text(text, start, n)
      END;
      values[v].kind := kind; values[v].start := start; values[v].length := n; values[v].integer := x
    END
  END Scalar;

  PROCEDURE ReadValue(VAR text: ARRAY OF CHAR; VAR values: ARRAY OF Value; depth: INTEGER): INTEGER;
    VAR v, child, tail, start, n, mark, nameStart, nameLength: INTEGER;
      empty, member: BOOLEAN;
  BEGIN
    v := 0;
    IF good & (depth <= MaxDepth) & (nodes < LEN(values)-1) & (nodes < 255) THEN
      INC(nodes); v := nodes; CLEAR(values[v]);
      empty := Open(text, ValueTag);
      IF good THEN
        mark := pos;
        IF ~empty THEN Skip(text) END;
        IF ~empty & (Opening(text, ArrayTag) OR Opening(text, StructTag)) THEN
          member := Opening(text, StructTag); tail := 0;
          IF member THEN values[v].kind := Struct; empty := Open(text, StructTag)
          ELSE
            values[v].kind := Array; Container(text, ArrayTag); Skip(text); empty := Open(text, DataTag)
          END;
          Skip(text);
          WHILE good & ~empty & ((member & Opening(text, MemberTag)) OR (~member & Opening(text, ValueTag))) DO
            IF member THEN Container(text, MemberTag); Skip(text); TextElement(text, FieldTag, nameStart, nameLength); Skip(text) END;
            child := ReadValue(text, values, depth+1);
            IF good THEN
              IF member THEN
                values[child].nameStart := nameStart; values[child].nameLength := nameLength;
                Skip(text); Close(text, MemberTag)
              END;
              IF tail = 0 THEN values[v].first := child ELSE values[tail].next := child END;
              tail := child
            END;
            Skip(text)
          END;
          IF member THEN
            IF ~empty THEN Close(text, StructTag) END
          ELSE
            IF ~empty THEN Close(text, DataTag) END;
            Skip(text); Close(text, ArrayTag)
          END;
          empty := FALSE; Skip(text)
        ELSIF ~empty & Opening(text, StringTag) THEN Scalar(text, values, StringTag, String, v); Skip(text)
        ELSIF ~empty & Opening(text, IntTag) THEN Scalar(text, values, IntTag, Int, v); Skip(text)
        ELSIF ~empty & Opening(text, I4Tag) THEN Scalar(text, values, I4Tag, Int, v); Skip(text)
        ELSIF ~empty & Opening(text, BooleanTag) THEN Scalar(text, values, BooleanTag, Boolean, v); Skip(text)
        ELSIF ~empty & Opening(text, DoubleTag) THEN Scalar(text, values, DoubleTag, Double, v); Skip(text)
        ELSIF ~empty & Opening(text, DateTag) THEN Scalar(text, values, DateTag, Date, v); Skip(text)
        ELSIF ~empty & Opening(text, BinaryTag) THEN Scalar(text, values, BinaryTag, Binary, v); Skip(text)
        ELSE
          pos := mark; start := pos; n := 0;
          IF ~empty THEN Content(text, start, n) END;
          values[v].kind := String; values[v].start := start; values[v].length := n
        END;
        IF ~empty THEN Close(text, ValueTag) END
      END
    ELSE good := FALSE
    END
    RETURN v
  END ReadValue;

  PROCEDURE CopyText*(text: ARRAY OF CHAR; start, n: INTEGER; VAR dest: ARRAY OF CHAR): BOOLEAN;
    VAR i: INTEGER; ok: BOOLEAN;
  BEGIN
    ok := (start >= 0) & (n >= 0) & (start <= LEN(text)) & (n <= LEN(text)-start) & (n < LEN(dest));
    IF ok THEN
      FOR i := 0 TO n-1 DO dest[i] := text[start+i] END;
      dest[n] := 0X
    END
    RETURN ok
  END CopyText;

  PROCEDURE BeginDocument(text: ARRAY OF CHAR; length: INTEGER);
  BEGIN
    pos := 0; limit := length; nodes := 0;
    good := (length < LEN(text)) & ValidUTF8(text, length);
    IF Take(text, $EFBBBF00$) THEN END;
    IF Take(text, "<?xml") THEN
      good := (pos < length) & White(text[pos]);
      WHILE good & (pos < length) & ~Match(text, pos, "?>") DO INC(pos) END;
      good := Take(text, "?>")
    END;
    Skip(text)
  END BeginDocument;

  PROCEDURE ParseCall*(VAR text: Body; length: INTEGER;
      VAR start, count: INTEGER; VAR params: Params; VAR paramCount: INTEGER;
      VAR values: Values; VAR valueCount: INTEGER): BOOLEAN;
    VAR v: INTEGER; empty: BOOLEAN;
  BEGIN
    paramCount := 0; BeginDocument(text, length);
    Container(text, CallTag); Skip(text); TextElement(text, NameTag, start, count);
    Skip(text);
    IF Opening(text, ParamsTag) THEN
      empty := Open(text, ParamsTag); Skip(text);
      WHILE ~empty & Opening(text, ParamTag) & (paramCount < MaxParams) DO
        Container(text, ParamTag); Skip(text);
        v := ReadValue(text, values, 1); Skip(text); Close(text, ParamTag);
        IF good THEN params[paramCount] := v; INC(paramCount) END;
        Skip(text)
      END;
      IF ~empty THEN Close(text, ParamsTag) END;
      Skip(text)
    END;
    Close(text, CallTag); Skip(text); valueCount := nodes
    RETURN good & (pos = length)
  END ParseCall;

  PROCEDURE ParseReplyBuffered*(VAR text: ARRAY OF CHAR; length: INTEGER;
      VAR values: ARRAY OF Value; VAR valueCount, root: INTEGER; VAR fault: BOOLEAN): BOOLEAN;
    VAR v: INTEGER;
  BEGIN
    root := 0; valueCount := 0; BeginDocument(text, length);
    Container(text, ResponseTag); Skip(text);
    fault := Opening(text, FaultTag);
    IF fault THEN Container(text, FaultTag)
    ELSE Container(text, ParamsTag); Skip(text); Container(text, ParamTag)
    END;
    Skip(text); v := ReadValue(text, values, 1); Skip(text);
    IF fault THEN Close(text, FaultTag)
    ELSE Close(text, ParamTag); Skip(text); Close(text, ParamsTag)
    END;
    Skip(text); Close(text, ResponseTag); Skip(text);
    IF good & (pos = length) THEN root := v; valueCount := nodes END
    RETURN root # 0
  END ParseReplyBuffered;

  PROCEDURE ParseReply*(VAR text: Body; length: INTEGER;
      VAR values: Values; VAR valueCount, root: INTEGER; VAR fault: BOOLEAN): BOOLEAN;
  BEGIN
    RETURN ParseReplyBuffered(text, length, values, valueCount, root, fault)
  END ParseReply;
END XmlRpc.
