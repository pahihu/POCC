MODULE Texts; (*Stream adaptation of Project Oberon Texts, JG/NW*)
  IMPORT SYSTEM, Files, Machine;

  CONST
    Inval* = 0; Name* = 1; String* = 2; Int* = 3; Real* = 4; Char* = 6;
    OK* = 0; IOError* = 1; Full* = 2; Range* = 3;
    TAB = 09X; LF = 0AX; CR = 0DX; Quote = 22X;
    MinNormal = 00800000R; MaxReal = 7F7FFFFFR;
    MaxScale = 1000000;

  TYPE
    Text* = RECORD
      file: Files.File;
      data, len, capacity: INTEGER (*data = 0 selects the file rider*)
    END;
    Buffer* = POINTER TO Text;

    Reader* = RECORD
      eot*: BOOLEAN;
      res*: INTEGER;
      data, pos, limit: INTEGER;
      rider: Files.Rider
    END;

    Scanner* = RECORD (Reader)
      nextCh*: CHAR;
      line*, class*, i*: INTEGER;
      x*: REAL;
      c*: CHAR;
      len*: INTEGER;
      s*: ARRAY 32 OF CHAR
    END;

    Writer* = RECORD
      pos*, res*: INTEGER;
      buf*: Buffer;
      rider: Files.Rider
    END;

  PROCEDURE Open*(VAR T: Text; file: Files.File);
  BEGIN
    CLEAR(T); T.file := file
  END Open;

  PROCEDURE OpenArray*(VAR T: Text; VAR data: ARRAY OF CHAR; len: INTEGER);
    (*Borrow the caller's buffer for the lifetime of the stream.*)
  BEGIN
    ASSERT((len >= 0) & (len <= LEN(data)));
    CLEAR(T); T.data := SYSTEM.ADR(data); T.len := len; T.capacity := LEN(data)
  END OpenArray;

  PROCEDURE Length*(T: Text): INTEGER;
    VAR len: INTEGER;
  BEGIN
    IF T.data = 0 THEN len := Files.Length(T.file) ELSE len := T.len END
    RETURN len
  END Length;

  PROCEDURE StartPos(pos, len: INTEGER): INTEGER;
  BEGIN
    IF pos < 0 THEN pos := 0 ELSIF pos > len THEN pos := len END
    RETURN pos
  END StartPos;

  PROCEDURE OpenReader*(VAR R: Reader; T: Text; pos: INTEGER);
  BEGIN
    R.data := T.data; R.eot := FALSE; R.res := OK;
    Files.Set(R.rider, T.file, pos);
    IF R.data # 0 THEN R.limit := T.len; R.pos := StartPos(pos, T.len) END
  END OpenReader;

  PROCEDURE Read*(VAR R: Reader; VAR ch: CHAR);
  BEGIN
    ch := 0X;
    IF ~R.eot THEN
      IF R.data = 0 THEN
        Files.Read(R.rider, ch);
        R.eot := R.rider.res # 0;
        IF R.eot & ~R.rider.eof THEN R.res := IOError END
      ELSIF R.pos < R.limit THEN
        SYSTEM.GET(R.data + R.pos, ch); INC(R.pos)
      ELSE R.eot := TRUE
      END
    END
  END Read;

  PROCEDURE Pos*(VAR R: Reader): INTEGER;
    VAR pos: INTEGER;
  BEGIN
    IF R.data = 0 THEN pos := Files.Pos(R.rider) ELSE pos := R.pos END
    RETURN pos
  END Pos;

  PROCEDURE OpenScanner*(VAR S: Scanner; T: Text; pos: INTEGER);
  BEGIN
    OpenReader(S, T, pos);
    S.line := 0; S.class := Inval; S.nextCh := " ";
    S.i := 0; S.x := 0.0; S.c := 0X; S.len := 0; S.s[0] := 0X
  END OpenScanner;

  PROCEDURE Letter(ch: CHAR): BOOLEAN;
  BEGIN RETURN ("A" <= ch) & (ch <= "Z") OR ("a" <= ch) & (ch <= "z")
  END Letter;

  PROCEDURE Digit(ch: CHAR): BOOLEAN;
  BEGIN RETURN ("0" <= ch) & (ch <= "9")
  END Digit;

  PROCEDURE HexDigit(ch: CHAR): BOOLEAN;
  BEGIN RETURN Digit(ch) OR ("A" <= ch) & (ch <= "F")
  END HexDigit;

  PROCEDURE ScanReal(VAR S: Scanner; VAR ch: CHAR; m, scale: INTEGER; neg: BOOLEAN);
    VAR digit, exponent: INTEGER; x: REAL; valid, minus: BOOLEAN;
  BEGIN
    Read(S, ch);
    WHILE Digit(ch) DO
      IF (m < 1000000) & (scale > -MaxScale) THEN
        m := 10*m + ORD(ch) - ORD("0"); DEC(scale)
      END;
      Read(S, ch)
    END;
    valid := TRUE;
    IF ch = "E" THEN
      Read(S, ch); minus := ch = "-";
      IF minus OR (ch = "+") THEN Read(S, ch) END;
      valid := Digit(ch); exponent := 0;
      WHILE Digit(ch) DO
        digit := ORD(ch) - ORD("0");
        IF exponent < MaxScale THEN exponent := exponent*10 + digit END;
        Read(S, ch)
      END;
      IF minus THEN DEC(scale, exponent) ELSE INC(scale, exponent) END
    END;
    x := 0.0;
    IF valid & (m # 0) THEN
      x := FLT(m);
      WHILE (scale < 0) & (x >= MinNormal) DO x := x / 10.0; INC(scale) END;
      WHILE (scale > 0) & (x < MaxReal / 10.0) DO x := x * 10.0; DEC(scale) END;
      valid := scale <= 0;
      IF x < MinNormal THEN x := 0.0 END
    END;
    IF valid THEN
      IF neg THEN x := -x END;
      S.x := x; S.class := Real
    END
  END ScanReal;

  PROCEDURE ScanNumber(VAR S: Scanner; VAR ch: CHAR; neg: BOOLEAN);
    VAR d, n, h, m, scale: INTEGER; decimal, intOK, hexOK: BOOLEAN;
  BEGIN
    n := 0; h := 0; m := 0; scale := 0;
    decimal := TRUE; intOK := TRUE; hexOK := TRUE;
    REPEAT
      IF Digit(ch) THEN d := ORD(ch) - ORD("0")
      ELSE d := ORD(ch) - ORD("A") + 10; decimal := FALSE
      END;
      IF decimal THEN
        (*Accumulate negatively to represent the most negative INTEGER.*)
        IF intOK & ((n > -214748364) OR (n = -214748364) & (d <= 8)) THEN
          n := 10*n - d
        ELSE intOK := FALSE
        END;
        IF m < 1000000 THEN m := 10*m + d
        ELSIF scale < MaxScale THEN INC(scale)
        END
      END;
      IF LSR(h, 28) # 0 THEN hexOK := FALSE END;
      h := LSL(h, 4) + d;
      Read(S, ch)
    UNTIL ~HexDigit(ch);
    IF ch = "H" THEN
      Read(S, ch);
      IF hexOK & (~neg OR (h >= 0) OR (h = Machine.MostNeg)) THEN
        IF neg & (h # Machine.MostNeg) THEN h := -h END;
        S.i := h; S.class := Int
      END
    ELSIF (ch = ".") & decimal THEN ScanReal(S, ch, m, scale, neg)
    ELSIF decimal & intOK & (neg OR (n # Machine.MostNeg)) THEN
      IF ~neg THEN n := -n END;
      S.i := n; S.class := Int
    END
  END ScanNumber;

  PROCEDURE Scan*(VAR S: Scanner);
    VAR ch: CHAR; i: INTEGER; long, neg: BOOLEAN;
  BEGIN
    ch := S.nextCh; S.class := Inval; S.len := 0; S.s[0] := 0X;
    WHILE (ch = " ") OR (ch = TAB) OR (ch = CR) OR (ch = LF) DO
      IF ch = CR THEN
        INC(S.line); Read(S, ch);
        IF ch = LF THEN Read(S, ch) END
      ELSE
        IF ch = LF THEN INC(S.line) END;
        Read(S, ch)
      END
    END;
    IF ~S.eot THEN
      i := 0; long := FALSE;
      IF Letter(ch) THEN
        REPEAT
          IF i < LEN(S.s)-1 THEN S.s[i] := ch; INC(i) ELSE long := TRUE END;
          Read(S, ch)
        UNTIL ~(Letter(ch) OR Digit(ch) OR (ch = "."));
        IF ~long THEN S.class := Name; S.len := i END
      ELSIF ch = Quote THEN
        Read(S, ch);
        WHILE (ch # Quote) & (ch >= " ") DO
          IF i < LEN(S.s)-1 THEN S.s[i] := ch; INC(i) ELSE long := TRUE END;
          Read(S, ch)
        END;
        IF ch = Quote THEN
          IF ~long THEN S.class := String; S.len := i+1 END;
          Read(S, ch)
        END
      ELSE
        neg := ch = "-";
        IF neg THEN Read(S, ch) END;
        IF Digit(ch) THEN ScanNumber(S, ch, neg)
        ELSE
          S.class := Char;
          IF neg THEN S.c := "-" ELSE S.c := ch; Read(S, ch) END
        END
      END;
      S.s[i] := 0X
    END;
    IF S.res # OK THEN S.class := Inval END;
    S.nextCh := ch
  END Scan;

  PROCEDURE OpenWriter*(VAR W: Writer; VAR T: Text; pos: INTEGER);
    (*Borrow T and its backing storage until the writer is no longer used.*)
  BEGIN
    W.buf := SYSTEM.VAL(Buffer, SYSTEM.ADR(T)); W.res := OK;
    Files.Set(W.rider, T.file, pos);
    IF T.data = 0 THEN W.pos := Files.Pos(W.rider)
    ELSE W.pos := StartPos(pos, T.len)
    END
  END OpenWriter;

  PROCEDURE Write*(VAR W: Writer; ch: CHAR);
  BEGIN
    IF W.res = OK THEN
      IF W.buf.data = 0 THEN
        Files.Write(W.rider, ch);
        W.pos := Files.Pos(W.rider);
        IF W.rider.res # 0 THEN W.res := IOError END
      ELSE
        IF W.pos > W.buf.len THEN W.pos := W.buf.len END;
        IF W.pos < W.buf.capacity THEN
          SYSTEM.PUT(W.buf.data + W.pos, ch); INC(W.pos);
          IF W.pos > W.buf.len THEN W.buf.len := W.pos END
        ELSE W.res := Full
        END
      END
    END
  END Write;

  PROCEDURE Append*(T: Text; buf: Buffer);
    VAR r: Reader; w: Writer; target: Buffer; remaining, copied, i: INTEGER; ch: CHAR;
  BEGIN
    IF buf # NIL THEN
      (*Text parameters are passed by reference. Append also accepts exported
        text descriptors, such as a console log, which callers cannot pass as VAR.*)
      target := SYSTEM.VAL(Buffer, SYSTEM.ADR(T));
      remaining := Length(buf^);
      OpenReader(r, buf^, 0);
      OpenWriter(w, target^, Length(T));
      WHILE (remaining > 0) & ~r.eot & (w.res = OK) DO
        Read(r, ch);
        IF ~r.eot THEN
          Write(w, ch);
          IF w.res = OK THEN DEC(remaining) END
        END
      END;
      IF (buf.data # 0) & (target # buf) THEN
        copied := buf.len - remaining;
        IF copied > 0 THEN
          (*Keep any unwritten suffix at the start of the buffer for a retry.*)
          FOR i := 0 TO remaining-1 DO
            SYSTEM.GET(buf.data + copied + i, ch); SYSTEM.PUT(buf.data + i, ch)
          END;
          buf.len := remaining
        END
      END
    END
  END Append;

  PROCEDURE WriteLn*(VAR W: Writer);
  BEGIN Write(W, CR)
  END WriteLn;

  PROCEDURE WriteString*(VAR W: Writer; s: ARRAY OF CHAR);
    VAR i: INTEGER;
  BEGIN
    i := 0;
    WHILE (W.res = OK) & (i < LEN(s)) & (s[i] # 0X) DO Write(W, s[i]); INC(i) END
  END WriteString;

  PROCEDURE Pad(VAR W: Writer; n: INTEGER);
  BEGIN
    WHILE (W.res = OK) & (n > 0) DO Write(W, " "); DEC(n) END
  END Pad;

  PROCEDURE WriteInt*(VAR W: Writer; x, n: INTEGER);
    VAR i, d: INTEGER; neg: BOOLEAN; a: ARRAY 10 OF CHAR;
  BEGIN
    i := 0; neg := x < 0;
    IF x > 0 THEN x := -x END;
    REPEAT
      d := x MOD 10; IF d # 0 THEN d := 10-d END;
      a[i] := CHR(d + ORD("0")); INC(i);
      x := (x + 9) DIV 10
    UNTIL x = 0;
    IF neg & (n > 0) THEN DEC(n) END;
    IF n > i THEN Pad(W, n-i) END;
    IF neg THEN Write(W, "-") END;
    REPEAT DEC(i); Write(W, a[i]) UNTIL i = 0
  END WriteInt;

  PROCEDURE WriteHex*(VAR W: Writer; x: INTEGER);
    VAR i, d: INTEGER;
  BEGIN
    Write(W, " ");
    FOR i := 28 TO 0 BY -4 DO
      d := LSR(x, i) MOD 16;
      IF d < 10 THEN Write(W, CHR(ORD("0")+d))
      ELSE Write(W, CHR(ORD("A")+d-10))
      END
    END
  END WriteHex;

  PROCEDURE WritePair(VAR W: Writer; ch: CHAR; x: INTEGER);
  BEGIN
    Write(W, ch); Write(W, CHR(x DIV 10 + ORD("0"))); Write(W, CHR(x MOD 10 + ORD("0")))
  END WritePair;

  PROCEDURE Ten(n: INTEGER): INTEGER;
    VAR p: INTEGER;
  BEGIN
    p := 1;
    WHILE n > 0 DO p := p*10; DEC(n) END
    RETURN p
  END Ten;

  PROCEDURE WriteFraction(VAR W: Writer; x, places: INTEGER);
    VAR d: INTEGER;
  BEGIN
    Write(W, "."); d := Ten(places);
    WHILE d > 1 DO
      d := d DIV 10;
      Write(W, CHR(x DIV d + ORD("0"))); x := x MOD d
    END
  END WriteFraction;

  PROCEDURE Round(x: REAL): INTEGER;
    VAR n: INTEGER;
  BEGIN
    n := FLOOR(x);
    IF (x < 8388608.0) & (x - FLT(n) >= 0.5) THEN INC(n) END
    RETURN n
  END Round;

  PROCEDURE WriteReal*(VAR W: Writer; x: REAL; n: INTEGER);
    VAR exponent, places, p, m, bits: INTEGER; neg: BOOLEAN;
  BEGIN
    bits := ASR(SYSTEM.VAL(INTEGER, x), 23) MOD 256;
    IF bits = 0 THEN
      WriteString(W, "  0"); IF n > 3 THEN Pad(W, n-3) END
    ELSIF bits = 255 THEN WriteString(W, " NaN ")
    ELSE
      neg := x < 0.0; x := ABS(x); exponent := 0;
      WHILE x >= 10.0 DO x := x / 10.0; INC(exponent) END;
      WHILE x < 1.0 DO x := x * 10.0; DEC(exponent) END;
      places := 0; IF n > 8 THEN places := StartPos(n-8, 6) END;
      IF n > 14 THEN Pad(W, n-14) END;
      p := Ten(places); m := Round(x * FLT(p));
      IF m >= 10*p THEN m := m DIV 10; INC(exponent) END;
      Write(W, " ");
      IF neg THEN Write(W, "-") ELSE Write(W, " ") END;
      Write(W, CHR(m DIV p + ORD("0"))); WriteFraction(W, m MOD p, places);
      Write(W, "E");
      IF exponent < 0 THEN WritePair(W, "-", -exponent)
      ELSE WritePair(W, "+", exponent)
      END
    END
  END WriteReal;

  PROCEDURE WriteRealFix*(VAR W: Writer; x: REAL; n, k: INTEGER);
    VAR p, m, i, digits, bits: INTEGER; neg: BOOLEAN; scaled: REAL;
  BEGIN
    IF W.res = OK THEN
      bits := ASR(SYSTEM.VAL(INTEGER, x), 23) MOD 256;
      k := StartPos(k, 7); p := Ten(k); neg := x < 0.0;
      IF (bits < 255) & (ABS(x) < 4F000000R / FLT(p)) THEN
        scaled := ABS(x) * FLT(p);
        IF scaled < 4F000000R THEN
          m := Round(scaled); i := m DIV p; digits := 1;
          WHILE i >= 10 DO i := i DIV 10; INC(digits) END;
          IF n > k+3+digits THEN Pad(W, n-k-3-digits) END;
          Write(W, " "); IF neg THEN Write(W, "-") ELSE Write(W, " ") END;
          WriteInt(W, m DIV p, 0); WriteFraction(W, m MOD p, k)
        ELSE W.res := Range
        END
      ELSE W.res := Range
      END
    END
  END WriteRealFix;

  PROCEDURE WriteClock*(VAR W: Writer; d: INTEGER);
  BEGIN
    WritePair(W, " ", d DIV 20000H MOD 20H);
    WritePair(W, ".", d DIV 400000H MOD 10H);
    WritePair(W, ".", d DIV 4000000H MOD 40H);
    WritePair(W, " ", d DIV 1000H MOD 20H);
    WritePair(W, ":", d DIV 40H MOD 40H);
    WritePair(W, ":", d MOD 40H)
  END WriteClock;
END Texts.
