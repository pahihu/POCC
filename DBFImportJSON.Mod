MODULE DBFImportJSON;
  IMPORT Drive := FlatDrive, Raw := FlatDir, FlatFiles, DBF, DBFText;

  CONST OK* = DBF.OK; Closed* = DBF.Closed; BadArgument* = DBF.BadArgument;
    Corrupt* = DBF.Corrupt; IOError* = DBF.IOError; BufferSmall* = DBF.BufferSmall;
    Busy* = 14; MaxField* = 4095;
    End = -1; Quote = 22H; Backslash = 5CH; ExpLimit = MaxField+32;

  TYPE Reader = RECORD
    data: ARRAY 256 OF BYTE;
    next, count, pos, ch, status: INTEGER
  END;

  VAR res*: INTEGER;
    active: BOOLEAN;
    text: ARRAY MaxField+1 OF CHAR;

  PROCEDURE Next(VAR r: Reader; VAR json: FlatFiles.File);
    VAR n, got: INTEGER;
  BEGIN
    IF r.ch # End THEN INC(r.pos) END;
    r.ch := End;
    IF r.status = OK THEN
      IF (r.next = r.count) & (json.pos < json.size) THEN
        n := json.size-json.pos;
        IF n > LEN(r.data) THEN n := LEN(r.data) END;
        got := Raw.Read(json, r.data, n);
        IF (got # n) OR (Drive.res # Drive.OK) THEN r.status := IOError
        ELSE r.next := 0; r.count := n
        END
      END;
      IF (r.status = OK) & (r.next < r.count) THEN
        r.ch := r.data[r.next]; INC(r.next)
      END
    END
  END Next;

  PROCEDURE Seek(VAR r: Reader; VAR json: FlatFiles.File; pos: INTEGER);
  BEGIN
    Raw.Seek(json, pos);
    IF Drive.res # Drive.OK THEN r.status := IOError
    ELSE
      r.pos := pos; r.ch := End; r.next := 0; r.count := 0;
      Next(r, json)
    END
  END Seek;

  PROCEDURE Space(VAR r: Reader; VAR json: FlatFiles.File);
  BEGIN
    WHILE (r.ch = 20H) OR (r.ch = 09H) OR (r.ch = 0AH) OR (r.ch = 0DH) DO Next(r, json) END
  END Space;

  PROCEDURE Require(VAR r: Reader; VAR json: FlatFiles.File; expected: INTEGER);
  BEGIN
    IF r.status = OK THEN
      IF r.ch = expected THEN Next(r, json) ELSE r.status := Corrupt END
    END
  END Require;

  PROCEDURE Literal(VAR r: Reader; VAR json: FlatFiles.File; word: ARRAY OF CHAR);
    VAR i: INTEGER;
  BEGIN
    i := 0;
    WHILE (r.status = OK) & (word[i] # 0X) DO Require(r, json, ORD(word[i])); INC(i) END
  END Literal;

  PROCEDURE Push(VAR r: Reader; VAR n: INTEGER; value: INTEGER);
  BEGIN
    IF r.status = OK THEN
      IF n = MaxField THEN r.status := BufferSmall
      ELSE text[n] := CHR(value); INC(n)
      END
    END
  END Push;

  PROCEDURE Digit(ch: INTEGER): BOOLEAN;
  BEGIN RETURN (ch >= 30H) & (ch <= 39H)
  END Digit;

  PROCEDURE HexWord(VAR r: Reader; VAR json: FlatFiles.File): INTEGER;
    VAR i, digit, value: INTEGER;
  BEGIN
    i := 0; value := 0;
    WHILE (i < 4) & (r.status = OK) DO
      digit := -1;
      IF Digit(r.ch) THEN digit := r.ch-30H
      ELSIF (r.ch >= 41H) & (r.ch <= 46H) THEN digit := r.ch-37H
      ELSIF (r.ch >= 61H) & (r.ch <= 66H) THEN digit := r.ch-57H
      END;
      IF digit < 0 THEN r.status := Corrupt
      ELSE value := value*16+digit; INC(i); Next(r, json)
      END
    END
    RETURN value
  END HexWord;

  PROCEDURE Encode(VAR r: Reader; VAR n: INTEGER; value: INTEGER);
  BEGIN
    IF value = 0 THEN r.status := BadArgument
    ELSIF value < 80H THEN Push(r, n, value)
    ELSE
      IF value < 800H THEN Push(r, n, 0C0H+value DIV 64)
      ELSE
        IF value < 10000H THEN Push(r, n, 0E0H+value DIV 4096)
        ELSE
          Push(r, n, 0F0H+value DIV 262144);
          Push(r, n, 80H+value DIV 4096 MOD 64)
        END;
        Push(r, n, 80H+value DIV 64 MOD 64)
      END;
      Push(r, n, 80H+value MOD 64)
    END
  END Encode;

  PROCEDURE Escape(VAR r: Reader; VAR json: FlatFiles.File; VAR n: INTEGER);
    VAR ch, low: INTEGER;
  BEGIN
    Next(r, json); ch := r.ch;
    IF ch = ORD("u") THEN
      Next(r, json); ch := HexWord(r, json);
      IF (r.status = OK) & (ch >= 0D800H) & (ch <= 0DFFFH) THEN
        IF ch > 0DBFFH THEN r.status := Corrupt
        ELSE
          Require(r, json, Backslash); Require(r, json, ORD("u"));
          low := HexWord(r, json);
          IF r.status = OK THEN
            IF (low < 0DC00H) OR (low > 0DFFFH) THEN r.status := Corrupt
            ELSE ch := 10000H+(ch-0D800H)*1024+low-0DC00H
            END
          END
        END
      END;
      IF r.status = OK THEN Encode(r, n, ch) END
    ELSIF r.status = OK THEN
      IF ch = ORD("b") THEN ch := 8
      ELSIF ch = ORD("f") THEN ch := 12
      ELSIF ch = ORD("n") THEN ch := 10
      ELSIF ch = ORD("r") THEN ch := 13
      ELSIF ch = ORD("t") THEN ch := 9
      ELSIF (ch # Quote) & (ch # Backslash) & (ch # ORD("/")) THEN r.status := Corrupt
      END;
      IF r.status = OK THEN Push(r, n, ch); IF r.status = OK THEN Next(r, json) END END
    END
  END Escape;

  PROCEDURE UTF8(VAR r: Reader; VAR json: FlatFiles.File; VAR n: INTEGER);
    VAR lead, low, high, left: INTEGER;
  BEGIN
    lead := r.ch; low := 80H; high := 0BFH; left := 0;
    IF (lead >= 0C2H) & (lead <= 0DFH) THEN left := 1
    ELSIF (lead >= 0E0H) & (lead <= 0EFH) THEN
      left := 2;
      IF lead = 0E0H THEN low := 0A0H ELSIF lead = 0EDH THEN high := 9FH END
    ELSIF (lead >= 0F0H) & (lead <= 0F4H) THEN
      left := 3;
      IF lead = 0F0H THEN low := 90H ELSIF lead = 0F4H THEN high := 8FH END
    ELSE r.status := Corrupt
    END;
    IF r.status = OK THEN Push(r, n, lead); IF r.status = OK THEN Next(r, json) END END;
    WHILE (left > 0) & (r.status = OK) DO
      IF (r.ch < low) OR (r.ch > high) THEN r.status := Corrupt
      ELSE
        Push(r, n, r.ch); IF r.status = OK THEN Next(r, json) END;
        low := 80H; high := 0BFH; DEC(left)
      END
    END
  END UTF8;

  PROCEDURE String(VAR r: Reader; VAR json: FlatFiles.File; VAR n: INTEGER);
  BEGIN
    n := 0; Require(r, json, Quote);
    WHILE (r.status = OK) & (r.ch # Quote) DO
      IF r.ch < 20H THEN r.status := Corrupt
      ELSIF r.ch = Backslash THEN Escape(r, json, n)
      ELSIF r.ch >= 80H THEN UTF8(r, json, n)
      ELSE Push(r, n, r.ch); IF r.status = OK THEN Next(r, json) END
      END
    END;
    Require(r, json, Quote); text[n] := 0X
  END String;

  PROCEDURE Digits(VAR r: Reader; VAR json: FlatFiles.File; VAR n: INTEGER);
  BEGIN
    IF (r.status = OK) & ~Digit(r.ch) THEN r.status := Corrupt END;
    WHILE (r.status = OK) & Digit(r.ch) DO
      Push(r, n, r.ch); IF r.status = OK THEN Next(r, json) END
    END
  END Digits;

  PROCEDURE Exponent(VAR r: Reader; VAR json: FlatFiles.File): INTEGER;
    VAR value: INTEGER; negative: BOOLEAN;
  BEGIN
    value := 0; Next(r, json); negative := r.ch = 2DH;
    IF negative OR (r.ch = 2BH) THEN Next(r, json) END;
    IF (r.status = OK) & ~Digit(r.ch) THEN r.status := Corrupt END;
    WHILE (r.status = OK) & Digit(r.ch) DO
      IF value < ExpLimit THEN
        value := value*10+r.ch-30H;
        IF value > ExpLimit THEN value := ExpLimit END
      END;
      Next(r, json)
    END;
    IF negative THEN value := -value END
    RETURN value
  END Exponent;

  PROCEDURE Decimal(VAR r: Reader; n, point, width, precision: INTEGER;
      negative: BOOLEAN; VAR value: ARRAY OF CHAR);
    VAR first, last, whole, frac, i, out, cap: INTEGER;
  BEGIN
    first := 0; WHILE (first < n) & (text[first] = "0") DO INC(first) END;
    out := 0;
    IF first = n THEN value[0] := "0"; out := 1
    ELSE
      IF negative THEN value[0] := "-"; INC(out) END;
      whole := point-first; IF whole < 1 THEN whole := 1 END;
      cap := width-out-whole-1; IF cap < 0 THEN cap := 0 END;
      IF cap > precision THEN cap := precision END;
      last := n;
      WHILE (last > first) & (last-point > cap) & (text[last-1] = "0") DO DEC(last) END;
      frac := last-point; IF frac < 0 THEN frac := 0 END;
      IF (out+whole > width) OR (frac > cap) THEN r.status := DBF.Overflow
      ELSE
        IF first >= point THEN value[out] := "0"; INC(out)
        ELSE
          FOR i := first TO point-1 DO
            IF i < last THEN value[out] := text[i] ELSE value[out] := "0" END;
            INC(out)
          END
        END;
        IF frac > 0 THEN
          value[out] := "."; INC(out);
          FOR i := point TO last-1 DO
            IF i < first THEN value[out] := "0" ELSE value[out] := text[i] END;
            INC(out)
          END
        END
      END
    END;
    value[out] := 0X
  END Decimal;

  PROCEDURE Number(VAR r: Reader; VAR json: FlatFiles.File; width, precision: INTEGER;
      VAR value: ARRAY OF CHAR);
    VAR n, point: INTEGER; negative: BOOLEAN;
  BEGIN
    n := 0; negative := r.ch = 2DH;
    IF negative THEN Next(r, json) END;
    IF r.ch = 30H THEN
      Push(r, n, 30H); Next(r, json);
      IF (r.status = OK) & Digit(r.ch) THEN r.status := Corrupt END
    ELSE Digits(r, json, n)
    END;
    point := n;
    IF (r.status = OK) & (r.ch = 2EH) THEN Next(r, json); Digits(r, json, n) END;
    IF (r.status = OK) & ((r.ch = 65H) OR (r.ch = 45H)) THEN
      point := point+Exponent(r, json)
    END;
    IF r.status = OK THEN Decimal(r, n, point, width, precision, negative, value) END
  END Number;

  PROCEDURE CheckMemo(VAR r: Reader; n: INTEGER);
    VAR i: INTEGER;
  BEGIN
    IF text[n-1] = 1AX THEN r.status := BadArgument END;
    i := 0;
    WHILE (r.status = OK) & (i+1 < n) DO
      IF (text[i] = 1AX) & (text[i+1] = 1AX) THEN r.status := BadArgument END;
      INC(i)
    END
  END CheckMemo;

  PROCEDURE Value(VAR r: Reader; VAR json: FlatFiles.File; VAR t: DBF.Table;
      index: INTEGER; writeMemos: BOOLEAN; VAR hasMemo: BOOLEAN);
    VAR kind: CHAR; n, i, j: INTEGER; scalar: ARRAY 22 OF CHAR;
  BEGIN
    kind := t.fields[index].type;
    IF r.ch = ORD("n") THEN Literal(r, json, "null")
    ELSIF (kind = "C") OR (kind = "M") OR (kind = "D") THEN
      IF r.ch # Quote THEN r.status := BadArgument
      ELSE
        String(r, json, n);
        IF r.status = OK THEN
          IF kind = "M" THEN
            IF n > 0 THEN
              IF writeMemos THEN DBF.WriteMemo(t, index, text); r.status := DBF.res
              ELSE CheckMemo(r, n); hasMemo := TRUE
              END
            END
          ELSIF ~writeMemos THEN
            IF kind = "D" THEN
              IF (n = 10) & (text[4] = "-") & (text[7] = "-") THEN
                j := 0;
                FOR i := 0 TO 9 DO
                  IF (i # 4) & (i # 7) THEN scalar[j] := text[i]; INC(j) END
                END;
                scalar[j] := 0X; DBFText.Write(t, index, scalar); r.status := DBF.res
              ELSE r.status := BadArgument
              END
            ELSE DBFText.Write(t, index, text); r.status := DBF.res
            END
          END
        END
      END
    ELSIF kind = "L" THEN
      IF r.ch = ORD("t") THEN Literal(r, json, "true"); scalar[0] := "T"
      ELSIF r.ch = ORD("f") THEN Literal(r, json, "false"); scalar[0] := "F"
      ELSE r.status := BadArgument
      END;
      IF (r.status = OK) & ~writeMemos THEN
        scalar[1] := 0X; DBFText.Write(t, index, scalar); r.status := DBF.res
      END
    ELSIF kind = "N" THEN
      IF Digit(r.ch) OR (r.ch = 2DH) THEN
        Number(r, json, t.fields[index].length, t.fields[index].precision, scalar);
        IF (r.status = OK) & ~writeMemos THEN
          DBFText.Write(t, index, scalar); r.status := DBF.res
        END
      ELSE r.status := BadArgument
      END
    ELSE r.status := BadArgument
    END
  END Value;

  PROCEDURE Row(VAR r: Reader; VAR json: FlatFiles.File; VAR t: DBF.Table;
      writeMemos: BOOLEAN; VAR hasMemo: BOOLEAN);
    VAR seen: ARRAY DBF.MaxFields OF BOOLEAN; i, n, index, count: INTEGER;
  BEGIN
    FOR i := 0 TO t.fieldCount-1 DO seen[i] := FALSE END;
    Require(r, json, ORD("{")); Space(r, json); count := 0;
    IF (r.status = OK) & (r.ch # ORD("}")) THEN
      REPEAT
        IF count > 0 THEN Next(r, json); Space(r, json) END;
        String(r, json, n);
        IF r.status = OK THEN
          index := DBF.FieldIndex(t, text);
          IF (index < 0) OR seen[index] THEN r.status := BadArgument
          ELSE
            seen[index] := TRUE; INC(count);
            Space(r, json); Require(r, json, ORD(":")); Space(r, json);
            IF r.status = OK THEN Value(r, json, t, index, writeMemos, hasMemo) END;
            Space(r, json)
          END
        END
      UNTIL (r.status # OK) OR (r.ch # ORD(","))
    END;
    Require(r, json, ORD("}"));
    IF (r.status = OK) & (count # t.fieldCount) THEN r.status := BadArgument END
  END Row;

  PROCEDURE SameFile(a, b: FlatFiles.File): BOOLEAN;
  BEGIN RETURN b.open & (a.sector = b.sector) & (a.slot = b.slot)
  END SameFile;

  PROCEDURE Import*(VAR t: DBF.Table; VAR json: FlatFiles.File);
    VAR r: Reader; start: INTEGER; hasMemo, first: BOOLEAN;
  BEGIN
    IF active THEN res := Busy
    ELSIF ~json.open OR ~t.dbf.open THEN res := Closed
    ELSIF ~Drive.mounted THEN res := IOError
    ELSIF (t.fieldCount < 1) OR (t.fieldCount > DBF.MaxFields) THEN res := BadArgument
    ELSIF SameFile(json, t.dbf) OR SameFile(json, t.dbt) OR SameFile(json, t.idx) THEN res := BadArgument
    ELSE
      active := TRUE; r.status := OK;
      r.pos := json.pos; r.ch := End; r.next := 0; r.count := 0;
      Next(r, json); Space(r, json); Require(r, json, ORD("[")); Space(r, json);
      IF (r.status = OK) & (r.ch # ORD("]")) THEN
        first := TRUE;
        REPEAT
          IF ~first THEN Next(r, json); Space(r, json) END;
          start := r.pos; hasMemo := FALSE; first := FALSE;
          IF r.status = OK THEN DBF.Blank(t); r.status := DBF.res END;
          Row(r, json, t, FALSE, hasMemo); Space(r, json);
          IF (r.status = OK) & (r.ch # ORD(",")) & (r.ch # ORD("]")) THEN r.status := Corrupt END;
          IF (r.status = OK) & hasMemo THEN
            (*Validate the complete object before appending any memo blocks.*)
            Seek(r, json, start); Row(r, json, t, TRUE, hasMemo); Space(r, json)
          END;
          IF r.status = OK THEN DBF.WriteRecord(t); r.status := DBF.res END
        UNTIL (r.status # OK) OR (r.ch # ORD(","))
      END;
      Require(r, json, ORD("]")); Space(r, json);
      IF (r.status = OK) & (r.ch # End) THEN r.status := Corrupt END;
      IF json.pos # r.pos THEN
        Raw.Seek(json, r.pos);
        IF (r.status = OK) & (Drive.res # Drive.OK) THEN r.status := IOError END
      END;
      res := r.status; active := FALSE
    END
  END Import;

BEGIN active := FALSE; res := OK
END DBFImportJSON.
