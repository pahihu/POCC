MODULE DBFImportCSV;
  IMPORT Drive := FlatDrive, Raw := FlatDir, FlatFiles, DBF, DBFText;

  CONST OK* = DBF.OK; Closed* = DBF.Closed; BadArgument* = DBF.BadArgument;
    Corrupt* = DBF.Corrupt; IOError* = DBF.IOError; BufferSmall* = DBF.BufferSmall;
    Busy* = 14; MaxField* = 4095;
    Comma = 2CH; Quote = 22H; CR = 0DH; LF = 0AH; End = -1;

  TYPE
    Reader = RECORD
      file: FlatFiles.File;
      data: ARRAY 256 OF BYTE;
      next, count, ch, status: INTEGER
    END;
    Columns = ARRAY DBF.MaxFields OF BYTE;

  VAR res*: INTEGER;
    active: BOOLEAN;
    text: ARRAY MaxField+1 OF CHAR;

  PROCEDURE Next(VAR r: Reader);
    VAR n, got: INTEGER;
  BEGIN
    r.ch := End;
    IF r.status = OK THEN
      IF (r.next = r.count) & (r.file.pos < r.file.size) THEN
        n := r.file.size-r.file.pos;
        IF n > LEN(r.data) THEN n := LEN(r.data) END;
        got := Raw.Read(r.file, r.data, n);
        IF (got # n) OR (Drive.res # Drive.OK) THEN r.status := IOError
        ELSE r.next := 0; r.count := n
        END
      END;
      IF (r.status = OK) & (r.next < r.count) THEN r.ch := r.data[r.next]; INC(r.next) END
    END
  END Next;

  PROCEDURE Seek(VAR r: Reader; pos: INTEGER);
  BEGIN
    Raw.Seek(r.file, pos);
    IF Drive.res # Drive.OK THEN r.status := IOError END;
    r.next := 0; r.count := 0; Next(r)
  END Seek;

  PROCEDURE Position(r: Reader): INTEGER;
    VAR at: INTEGER;
  BEGIN
    at := r.file.pos-r.count+r.next;
    IF r.ch # End THEN DEC(at) END
    RETURN at
  END Position;

  PROCEDURE Append(VAR r: Reader; VAR length: INTEGER; ch: INTEGER);
  BEGIN
    IF ch = 0 THEN r.status := Corrupt
    ELSIF length = MaxField THEN r.status := BufferSmall
    ELSE text[length] := CHR(ch); INC(length); Next(r)
    END
  END Append;

  PROCEDURE Field(VAR r: Reader; VAR length: INTEGER; VAR more: BOOLEAN);
    VAR closed: BOOLEAN;
  BEGIN
    length := 0; more := FALSE;
    IF r.ch = Quote THEN
      Next(r); closed := FALSE;
      WHILE (r.status = OK) & ~closed & (r.ch # End) DO
        IF r.ch = Quote THEN
          Next(r);
          IF r.ch = Quote THEN Append(r, length, Quote)
          ELSE closed := TRUE
          END
        ELSE Append(r, length, r.ch)
        END
      END;
      IF (r.status = OK) & ~closed THEN r.status := Corrupt END
    ELSE
      WHILE (r.status = OK) & (r.ch # End) & (r.ch # Comma) &
            (r.ch # CR) & (r.ch # LF) DO
        IF r.ch = Quote THEN r.status := Corrupt ELSE Append(r, length, r.ch) END
      END
    END;
    text[length] := 0X;
    IF r.status = OK THEN
      IF r.ch = Comma THEN more := TRUE; Next(r)
      ELSIF r.ch = CR THEN Next(r); IF r.ch = LF THEN Next(r) END
      ELSIF r.ch = LF THEN Next(r)
      ELSIF r.ch # End THEN r.status := Corrupt
      END
    END
  END Field;

  PROCEDURE Header(VAR r: Reader; VAR t: DBF.Table; VAR columns: Columns);
    VAR seen: ARRAY DBF.MaxFields OF BOOLEAN; i, index, length: INTEGER; more: BOOLEAN;
  BEGIN
    FOR i := 0 TO t.fieldCount-1 DO seen[i] := FALSE END;
    (*Allow a UTF-8 BOM before the header.*)
    IF r.ch = 0EFH THEN
      Next(r);
      IF (r.status = OK) & (r.ch = 0BBH) THEN Next(r);
        IF (r.status = OK) & (r.ch = 0BFH) THEN Next(r)
        ELSIF r.status = OK THEN r.status := Corrupt
        END
      ELSIF r.status = OK THEN r.status := Corrupt
      END
    END;
    i := 0;
    WHILE (r.status = OK) & (i < t.fieldCount) DO
      Field(r, length, more);
      IF r.status = OK THEN
        index := DBF.FieldIndex(t, text);
        IF (index < 0) OR seen[index] OR (more & (i = t.fieldCount-1)) OR
            (~more & (i < t.fieldCount-1)) THEN r.status := BadArgument
        ELSE columns[i] := index; seen[index] := TRUE
        END
      END;
      INC(i)
    END
  END Header;

  PROCEDURE CheckMemo(VAR r: Reader; length: INTEGER);
    VAR i: INTEGER;
  BEGIN
    IF text[length-1] = 1AX THEN r.status := BadArgument END;
    i := 0;
    WHILE (r.status = OK) & (i+1 < length) DO
      IF (text[i] = 1AX) & (text[i+1] = 1AX) THEN r.status := BadArgument END;
      INC(i)
    END
  END CheckMemo;

  PROCEDURE Row(VAR r: Reader; VAR t: DBF.Table; columns: Columns;
      writeMemos: BOOLEAN; VAR hasMemo: BOOLEAN);
    VAR i, index, length: INTEGER; more: BOOLEAN;
  BEGIN
    i := 0;
    WHILE (r.status = OK) & (i < t.fieldCount) DO
      Field(r, length, more);
      IF r.status = OK THEN
        IF (more & (i = t.fieldCount-1)) OR (~more & (i < t.fieldCount-1)) THEN
          r.status := Corrupt
        ELSE
          index := columns[i];
          IF t.fields[index].type = "M" THEN
            IF length > 0 THEN
              IF writeMemos THEN DBF.WriteMemo(t, index, text); r.status := DBF.res
              ELSE CheckMemo(r, length); hasMemo := TRUE
              END
            END
          ELSIF ~writeMemos THEN DBFText.Write(t, index, text); r.status := DBF.res
          END
        END
      END;
      INC(i)
    END
  END Row;

  PROCEDURE SameFile(a, b: FlatFiles.File): BOOLEAN;
  BEGIN RETURN b.open & (a.sector = b.sector) & (a.slot = b.slot)
  END SameFile;

  PROCEDURE Import*(VAR t: DBF.Table; csv: FlatFiles.File);
    VAR r: Reader; columns: Columns; start: INTEGER; hasMemo: BOOLEAN;
  BEGIN
    IF active THEN res := Busy
    ELSIF ~csv.open OR ~t.dbf.open THEN res := Closed
    ELSIF (t.fieldCount < 1) OR (t.fieldCount > DBF.MaxFields) THEN res := BadArgument
    ELSIF SameFile(csv, t.dbf) OR SameFile(csv, t.dbt) OR SameFile(csv, t.idx) THEN res := BadArgument
    ELSE
      active := TRUE; r.status := OK;
      Raw.OpenExact(r.file, csv.name);
      IF Drive.res # Drive.OK THEN r.status := IOError
      ELSE
        IF ~SameFile(csv, r.file) THEN r.status := BadArgument
        ELSE Seek(r, csv.pos)
        END;
        IF r.status = OK THEN
          IF r.ch = End THEN r.status := Corrupt ELSE Header(r, t, columns) END
        END;
        WHILE (r.status = OK) & (r.ch # End) DO
          start := Position(r); hasMemo := FALSE;
          DBF.Blank(t); r.status := DBF.res;
          Row(r, t, columns, FALSE, hasMemo);
          IF (r.status = OK) & hasMemo THEN
            (*Write DBT blocks only after checking the entire CSV record.*)
            Seek(r, start); Row(r, t, columns, TRUE, hasMemo)
          END;
          IF r.status = OK THEN DBF.WriteRecord(t); r.status := DBF.res END
        END;
        Raw.CloseReader(r.file)
      END;
      res := r.status; active := FALSE
    END
  END Import;

BEGIN active := FALSE; res := OK
END DBFImportCSV.
