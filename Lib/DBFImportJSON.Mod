MODULE DBFImportJSON;
  IMPORT Drive := FlatDrive, Raw := FlatDir, FlatFiles, Riders, FlatFileRiders, P := JSONParser, DBF, DBFText;

  CONST OK* = DBF.OK; Closed* = DBF.Closed; BadArgument* = DBF.BadArgument;
    Corrupt* = DBF.Corrupt; IOError* = DBF.IOError; BufferSmall* = DBF.BufferSmall;
    Busy* = 14; MaxField* = 4095;
    Quote = 22X; ExpLimit = MaxField+32;

  TYPE Reader = RECORD (FlatFileRiders.Rider)
    offset, status: INTEGER; ch: CHAR
  END;

  VAR res*: INTEGER;
    active: BOOLEAN;
    text: ARRAY MaxField+1 OF CHAR;

  PROCEDURE Update(VAR r: Reader; status: INTEGER);
  BEGIN
    IF status = P.done THEN r.ch := P.At(r, r.offset) END;
    IF r.failed THEN r.status := IOError
    ELSIF status = P.bufferSmall THEN r.status := BufferSmall
    ELSIF status = P.nul THEN r.status := BadArgument
    ELSIF status # P.done THEN r.status := Corrupt
    END
  END Update;

  PROCEDURE Space(VAR r: Reader);
  BEGIN
    IF r.status = OK THEN P.Skip(r, r.offset); Update(r, P.done) END
  END Space;

  PROCEDURE Require(VAR r: Reader; expected: CHAR);
    VAR status: INTEGER;
  BEGIN
    IF r.status = OK THEN
      status := P.done; P.Require(r, r.offset, expected, status); Update(r, status)
    END
  END Require;

  PROCEDURE Literal(VAR r: Reader; word: ARRAY OF CHAR);
    VAR status: INTEGER;
  BEGIN
    status := P.done; P.Literal(r, r.offset, word, status); Update(r, status)
  END Literal;

  PROCEDURE String(VAR r: Reader; VAR n: INTEGER);
    VAR status: INTEGER;
  BEGIN
    IF r.status = OK THEN
      status := P.done; P.ReadString(r, r.offset, text, n, status); Update(r, status)
    END
  END String;

  PROCEDURE CopyDigits(VAR r: Reader; first, end: INTEGER; VAR n: INTEGER);
    VAR i: INTEGER;
  BEGIN
    i := first;
    WHILE (i < end) & ~r.failed DO
      text[n] := P.At(r, i);
      IF r.failed THEN r.offset := i
      ELSE INC(n); INC(i)
      END
    END
  END CopyDigits;

  PROCEDURE Exponent(VAR r: Reader; first, end: INTEGER): INTEGER;
    VAR i, value: INTEGER; ch: CHAR; negative: BOOLEAN;
  BEGIN
    value := 0;
    IF first < end THEN
      i := first+1; ch := P.At(r, i); negative := ch = "-";
      IF r.failed THEN r.offset := i END;
      IF negative OR (ch = "+") THEN INC(i) END;
      WHILE (i < end) & (value < ExpLimit) & ~r.failed DO
        value := value*10+ORD(P.At(r, i))-ORD("0");
        IF r.failed THEN r.offset := i END;
        IF value > ExpLimit THEN value := ExpLimit END;
        INC(i)
      END;
      IF negative THEN value := -value END
    END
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

  PROCEDURE Number(VAR r: Reader; width, precision: INTEGER; VAR value: ARRAY OF CHAR);
    VAR n, point, status: INTEGER; negative: BOOLEAN; parts: P.NumberParts;
  BEGIN
    status := P.done; negative := r.ch = "-";
    P.ScanNumber(r, r.offset, MaxField, parts, status);
    IF status = P.done THEN
      n := 0; CopyDigits(r, parts.whole, parts.point, n); point := n;
      CopyDigits(r, parts.fraction, parts.exponent, n);
      point := point+Exponent(r, parts.exponent, r.offset)
    END;
    Update(r, status);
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

  PROCEDURE Value(VAR r: Reader; VAR t: DBF.Table;
      index: INTEGER; writeMemos: BOOLEAN; VAR hasMemo: BOOLEAN);
    VAR kind: CHAR; n, i, j: INTEGER; scalar: ARRAY 22 OF CHAR;
  BEGIN
    kind := t.fields[index].type;
    IF r.ch = "n" THEN Literal(r, "null")
    ELSIF (kind = "C") OR (kind = "M") OR (kind = "D") THEN
      IF r.ch # Quote THEN r.status := BadArgument
      ELSE
        String(r, n);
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
      IF r.ch = "t" THEN Literal(r, "true"); scalar[0] := "T"
      ELSIF r.ch = "f" THEN Literal(r, "false"); scalar[0] := "F"
      ELSE r.status := BadArgument
      END;
      IF (r.status = OK) & ~writeMemos THEN
        scalar[1] := 0X; DBFText.Write(t, index, scalar); r.status := DBF.res
      END
    ELSIF kind = "N" THEN
      IF P.Digit(r.ch) OR (r.ch = "-") THEN
        Number(r, t.fields[index].length, t.fields[index].precision, scalar);
        IF (r.status = OK) & ~writeMemos THEN
          DBFText.Write(t, index, scalar); r.status := DBF.res
        END
      ELSE r.status := BadArgument
      END
    ELSE r.status := BadArgument
    END
  END Value;

  PROCEDURE Row(VAR r: Reader; VAR t: DBF.Table;
      writeMemos: BOOLEAN; VAR hasMemo: BOOLEAN);
    VAR seen: ARRAY DBF.MaxFields OF BOOLEAN; i, n, index, count: INTEGER;
  BEGIN
    FOR i := 0 TO t.fieldCount-1 DO seen[i] := FALSE END;
    Require(r, "{"); Space(r); count := 0;
    IF (r.status = OK) & (r.ch # "}") THEN
      REPEAT
        IF count > 0 THEN INC(r.offset); Space(r) END;
        String(r, n);
        IF r.status = OK THEN
          index := DBF.FieldIndex(t, text);
          IF (index < 0) OR seen[index] THEN r.status := BadArgument
          ELSE
            seen[index] := TRUE; INC(count);
            Space(r); Require(r, ":"); Space(r);
            IF r.status = OK THEN Value(r, t, index, writeMemos, hasMemo) END;
            Space(r)
          END
        END
      UNTIL (r.status # OK) OR (r.ch # ",")
    END;
    Require(r, "}");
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
      FlatFileRiders.Open(r, json); r.offset := json.pos;
      Space(r); Require(r, "["); Space(r);
      IF (r.status = OK) & (r.ch # "]") THEN
        first := TRUE;
        REPEAT
          IF ~first THEN INC(r.offset); Space(r) END;
          start := r.offset; hasMemo := FALSE; first := FALSE;
          IF r.status = OK THEN DBF.Blank(t); r.status := DBF.res END;
          Row(r, t, FALSE, hasMemo); Space(r);
          IF (r.status = OK) & (r.ch # ",") & (r.ch # "]") THEN r.status := Corrupt END;
          IF (r.status = OK) & hasMemo THEN
            (*Validate the complete object before appending any memo blocks.*)
            r.offset := start; Row(r, t, TRUE, hasMemo); Space(r)
          END;
          IF r.status = OK THEN DBF.WriteRecord(t); r.status := DBF.res END
        UNTIL (r.status # OK) OR (r.ch # ",")
      END;
      Require(r, "]"); Space(r);
      IF (r.status = OK) & (r.ch # 0X) THEN r.status := Corrupt END;
      IF json.pos # r.offset THEN
        Raw.Seek(json, r.offset);
        IF (r.status = OK) & (Drive.res # Drive.OK) THEN r.status := IOError END
      END;
      res := r.status; active := FALSE
    END
  END Import;

BEGIN active := FALSE; res := OK
END DBFImportJSON.
