MODULE DBFText;
  (*Field conversion for text editors. Numeric values stay in DBF decimal form.*)
  IMPORT DateTime, DBF;

  PROCEDURE Check(VAR t: DBF.Table; field: INTEGER);
  BEGIN
    IF ~t.dbf.open THEN DBF.SetResult(DBF.Closed)
    ELSIF ~(DBF.LoadedBit IN t.flags) THEN DBF.SetResult(DBF.NoRecord)
    ELSIF (field < 0) OR (field >= t.fieldCount) THEN DBF.SetResult(DBF.BadArgument)
    ELSE DBF.SetResult(DBF.OK)
    END
  END Check;

  PROCEDURE Read*(VAR t: DBF.Table; index: INTEGER; VAR text: ARRAY OF CHAR);
    VAR lo, hi, i: INTEGER; kind: CHAR; value: BOOLEAN;
  BEGIN
    Check(t, index);
    IF DBF.res = DBF.OK THEN
      kind := t.fields[index].type;
      IF kind = "C" THEN DBF.ReadString(t, index, text)
      ELSIF kind = "M" THEN DBF.ReadMemo(t, index, text)
      ELSIF kind = "L" THEN
        IF LEN(text) < 2 THEN DBF.SetResult(DBF.BufferSmall)
        ELSE
          text[0] := 0X; DBF.ReadBoolean(t, index, value);
          IF DBF.res = DBF.OK THEN
            IF value THEN text[0] := "T" ELSE text[0] := "F" END;
            text[1] := 0X
          ELSIF DBF.res = DBF.Empty THEN DBF.SetResult(DBF.OK)
          END
        END
      ELSE
        lo := t.offsets[index]; hi := lo + t.fields[index].length;
        WHILE (lo < hi) & (t.data[lo] = 32) DO INC(lo) END;
        WHILE (hi > lo) & (t.data[hi-1] = 32) DO DEC(hi) END;
        IF LEN(text) <= hi-lo THEN DBF.SetResult(DBF.BufferSmall)
        ELSE
          FOR i := 0 TO hi-lo-1 DO text[i] := CHR(t.data[lo+i]) END;
          text[hi-lo] := 0X
        END
      END
    END
  END Read;

  PROCEDURE Write*(VAR t: DBF.Table; index: INTEGER; text: ARRAY OF CHAR);
    VAR n, i, digits, fraction, offset: INTEGER; kind, ch: CHAR; date: DateTime.Date;
      point: BOOLEAN;
  BEGIN
    Check(t, index);
    IF DBF.res = DBF.OK THEN
      kind := t.fields[index].type;
      n := 0; WHILE (n < LEN(text)) & (text[n] # 0X) DO INC(n) END;
      IF n = LEN(text) THEN DBF.SetResult(DBF.BadArgument)
      ELSIF n = 0 THEN DBF.ClearField(t, index)
      ELSIF kind = "C" THEN DBF.WriteString(t, index, text)
      ELSIF kind = "M" THEN DBF.WriteMemo(t, index, text)
      ELSIF kind = "D" THEN
        IF (n = 8) & DateTime.ParseDate(text, date) THEN DBF.WriteDate(t, index, date)
        ELSE DBF.SetResult(DBF.BadArgument)
        END
      ELSIF kind = "L" THEN
        ch := text[0];
        IF (ch = "t") OR (ch = "f") THEN ch := CHR(ORD(ch)-32) END;
        IF (n = 1) & ((ch = "T") OR (ch = "F")) THEN DBF.WriteBoolean(t, index, ch = "T")
        ELSE DBF.SetResult(DBF.BadArgument)
        END
      ELSE
        i := 0; digits := 0; fraction := 0; point := FALSE;
        IF (text[0] = "+") OR (text[0] = "-") THEN INC(i) END;
        WHILE (i < n) & (DBF.res = DBF.OK) DO
          ch := text[i];
          IF (ch >= "0") & (ch <= "9") THEN
            INC(digits); IF point THEN INC(fraction) END
          ELSIF (ch = ".") & ~point & (t.fields[index].precision > 0) THEN point := TRUE
          ELSE DBF.SetResult(DBF.BadArgument)
          END;
          INC(i)
        END;
        IF (digits = 0) OR (fraction > t.fields[index].precision) THEN DBF.SetResult(DBF.BadArgument) END;
        IF DBF.res = DBF.OK THEN
          IF n > t.fields[index].length THEN DBF.SetResult(DBF.Overflow)
          ELSE
            DBF.ClearField(t, index); offset := t.offsets[index] + t.fields[index].length - n;
            FOR i := 0 TO n-1 DO t.data[offset+i] := ORD(text[i]) END
          END
        END
      END
    END
  END Write;

END DBFText.
