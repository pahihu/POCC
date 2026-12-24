MODULE DBF;
  IMPORT Raw := FlatDir, F := FlatFiles, Drive := FlatDrive, DateTime, T := DBFTypes, SYSTEM;
  CONST
    MaxFields* = T.MaxFields; MaxRecord* = T.MaxRecord;
    OK* = T.OK; IOError* = T.IOError; BadArgument* = T.BadArgument; Closed* = T.Closed;
    Corrupt* = T.Corrupt; Unsupported* = T.Unsupported; WrongType* = T.WrongType; NoRecord* = T.NoRecord;
    Empty* = T.Empty; Overflow* = T.Overflow; BufferSmall* = T.BufferSmall; NotFound* = T.NotFound;
    StaleIndex* = T.StaleIndex; NoIndex* = T.NoIndex;
    LoadedBit* = T.LoadedBit; DeletedBit* = T.DeletedBit; IndexValidBit* = T.IndexValidBit;
  TYPE
    FieldNameBytes = ARRAY 11 OF BYTE;
    FieldPtr = POINTER TO FieldDesc;
    HeaderBytes = ARRAY 32 OF BYTE;
    (*RISC5 little-endian layout; 16-bit lengths remain explicit bytes.*)
    Header = RECORD
      stamp: ARRAY 4 OF BYTE;
      count: INTEGER;
      headerLo, headerHi, recordLo, recordHi: BYTE;
      reserved: ARRAY 20 OF BYTE
    END;
    HeaderPtr = POINTER TO Header;
    MemoAllocation = RECORD next: INTEGER END;
    MemoAllocationPtr = POINTER TO MemoAllocation;
    FieldName* = T.FieldName; Field* = T.Field; Definition* = T.Definition;
    FieldDesc* = T.FieldDesc;
    Table* = T.Table; Hook* = T.Hook; Notification* = T.Notification;
  VAR res*: INTEGER;

  PROCEDURE FillRange(VAR data: ARRAY OF BYTE; start, count: INTEGER; value: BYTE);
    VAR i: INTEGER;
  BEGIN
    FOR i := start TO start + count - 1 DO data[i] := value END
  END FillRange;

  PROCEDURE Fill*(VAR data: ARRAY OF BYTE; value: BYTE);
    (*Fill the whole array; leave module status unchanged.*)
  BEGIN FillRange(data, 0, LEN(data), value) END Fill;

  PROCEDURE GetChars(b: ARRAY OF BYTE; off, n: INTEGER; VAR text: ARRAY OF CHAR);
    VAR i: INTEGER;
  BEGIN FOR i := 0 TO n-1 DO text[i] := CHR(b[off+i]) END
  END GetChars;

  PROCEDURE PutChars(VAR b: ARRAY OF BYTE; off, n: INTEGER; text: ARRAY OF CHAR);
    VAR i: INTEGER;
  BEGIN FOR i := 0 TO n-1 DO b[off+i] := ORD(text[i]) END
  END PutChars;

  PROCEDURE* Upper(ch: CHAR): CHAR;
  BEGIN IF (ch >= "a") & (ch <= "z") THEN ch := CHR(ORD(ch) - 32) END
    RETURN ch
  END Upper;

  PROCEDURE Same(a, b: ARRAY OF CHAR): BOOLEAN;
    VAR i: INTEGER; x, y: CHAR; equal, done: BOOLEAN;
  BEGIN i := 0; equal := TRUE; done := FALSE;
    WHILE equal & ~done DO
      x := Upper(a[i]); y := Upper(b[i]);
      equal := x = y; done := x = 0X; INC(i)
    END
    RETURN equal
  END Same;

  PROCEDURE FieldIndex*(VAR t: Table; name: ARRAY OF CHAR): INTEGER;
    VAR i, found: INTEGER;
  BEGIN res := OK; found := -1; i := 0;
    WHILE (i < t.fieldCount) & (i < MaxFields) & (found < 0) DO
      IF Same(t.fields[i].name, name) THEN found := i END; INC(i)
    END;
    IF found < 0 THEN res := NotFound END
    RETURN found
  END FieldIndex;

  PROCEDURE ReadAt(VAR f: F.File; pos: INTEGER; VAR b: ARRAY OF BYTE; n: INTEGER);
    VAR count: INTEGER;
  BEGIN Raw.Seek(f, pos);
    IF Drive.res # Drive.OK THEN res := IOError
    ELSE count := Raw.Read(f, b, n); IF count # n THEN res := IOError END
    END
  END ReadAt;

  PROCEDURE WriteAt(VAR f: F.File; pos: INTEGER; b: ARRAY OF BYTE; n: INTEGER);
    VAR count: INTEGER;
  BEGIN Raw.Seek(f, pos);
    IF Drive.res # Drive.OK THEN res := IOError
    ELSE count := Raw.Write(f, b, n); IF count # n THEN res := IOError END
    END
  END WriteAt;

  PROCEDURE Ready(VAR t: Table);
  BEGIN res := OK; IF ~t.dbf.open THEN res := Closed END
  END Ready;

  PROCEDURE Check(VAR t: Table; index: INTEGER; kind: CHAR);
  BEGIN
    Ready(t);
    IF res = OK THEN
      IF ~(LoadedBit IN t.flags) THEN res := NoRecord
      ELSIF (index < 0) OR (index >= t.fieldCount) THEN res := BadArgument
      ELSIF t.fields[index].type # kind THEN res := WrongType
      END
    END
  END Check;

  PROCEDURE Names(base: ARRAY OF CHAR; VAR dbf, dbt: Raw.Name);
    VAR i: INTEGER;
  BEGIN i := 0; res := OK;
    WHILE base[i] # 0X DO INC(i) END;
    IF (i = 0) OR (i > LEN(dbf) - 5) THEN res := BadArgument
    ELSE
      dbf := base; dbt := base;
      dbf[i] := "."; dbf[i+1] := "D"; dbf[i+2] := "B"; dbf[i+3] := "F"; dbf[i+4] := 0X;
      dbt[i] := "."; dbt[i+1] := "D"; dbt[i+2] := "B"; dbt[i+3] := "T"; dbt[i+4] := 0X
    END
  END Names;

  PROCEDURE SchemaField(VAR t: Table; i: INTEGER; field: FieldPtr; n, precision: INTEGER);
    VAR j, k: INTEGER; ch: CHAR;
  BEGIN k := 0;
    WHILE (k < 11) & (field.name[k] # 0X) DO
      ch := Upper(field.name[k]); field.name[k] := ch;
      IF ~(((ch >= "A") & (ch <= "Z")) OR (ch = "_") OR
        ((k > 0) & (ch >= "0") & (ch <= "9"))) THEN res := BadArgument END;
      INC(k)
    END;
    IF (k = 0) OR (k > 10) THEN res := BadArgument
    ELSE FillRange(SYSTEM.VAL(FieldNameBytes, field.name), k, 11-k, 0)
    END;
    FOR j := 0 TO i - 1 DO
      IF Same(field.name, t.fields[j].name) THEN res := BadArgument END
    END;
    ch := field.type;
    IF ch = "C" THEN
      IF (n < 1) OR (n > 254) OR (precision # 0) THEN res := BadArgument END
    ELSIF ch = "N" THEN
      IF (n < 1) OR (n > 20) OR (precision < 0) OR (precision > 15) OR
        ((precision > 0) & (precision + 2 > n)) THEN res := BadArgument END
    ELSIF ch = "L" THEN IF (n # 1) OR (precision # 0) THEN res := BadArgument END
    ELSIF ch = "D" THEN IF (n # 8) OR (precision # 0) THEN res := BadArgument END
    ELSIF ch = "M" THEN IF (n # 10) OR (precision # 0) THEN res := BadArgument END
    ELSE res := Unsupported
    END;
    IF res = OK THEN
      field.length := n; field.precision := precision;
      t.offsets[i] := t.recordSize; INC(t.recordSize, n);
      IF t.recordSize > MaxRecord THEN res := Unsupported END
    END
  END SchemaField;

  PROCEDURE Stamp(VAR b: ARRAY OF BYTE);
    VAR text: ARRAY DateTime.ISOSize OF CHAR; year: INTEGER;
  BEGIN DateTime.Now(text);
    year := (ORD(text[0])-48)*1000 + (ORD(text[1])-48)*100 +
    (ORD(text[2])-48)*10 + ORD(text[3])-48;
    b[1] := (year - 1900) MOD 256;
    b[2] := (ORD(text[5])-48)*10 + ORD(text[6])-48;
    b[3] := (ORD(text[8])-48)*10 + ORD(text[9])-48
  END Stamp;

  PROCEDURE WriteHeader(VAR t: Table);
    VAR b: Header;
  BEGIN Fill(SYSTEM.VAL(HeaderBytes, b), 0);
    b.stamp[0] := 3; IF t.dbt.open THEN b.stamp[0] := 83H END; Stamp(b.stamp);
    b.count := t.recordCount;
    b.headerLo := t.headerSize; b.headerHi := ROR(t.headerSize, 8);
    b.recordLo := t.recordSize; b.recordHi := ROR(t.recordSize, 8);
    WriteAt(t.dbf, 0, SYSTEM.VAL(HeaderBytes, b), 32)
  END WriteHeader;

  PROCEDURE ReadRecord*(VAR t: Table; number: INTEGER);
  BEGIN
    Ready(t);
    IF res = OK THEN
      IF (number < 0) OR (number >= t.recordCount) THEN res := NoRecord
      ELSE
        EXCL(t.flags, LoadedBit);
        ReadAt(t.dbf, t.headerSize + number*t.recordSize, t.data, t.recordSize);
        IF res = OK THEN
          IF (t.data[0] # 20H) & (t.data[0] # 2AH) THEN res := Corrupt
          ELSE t.recordNo := number; INCL(t.flags, LoadedBit);
            IF t.data[0] = 2AH THEN INCL(t.flags, DeletedBit) ELSE EXCL(t.flags, DeletedBit) END;
            IF t.onSelect # NIL THEN t.onSelect(t) END
          END
        END
      END
    END
  END ReadRecord;

  PROCEDURE SetResult*(code: INTEGER);
  BEGIN res := code END SetResult;

  PROCEDURE AttachHooks*(VAR t: Table; beforeWrite, afterWrite, onClose: Hook;
      onSelect: Notification);
  BEGIN Ready(t);
    IF res = OK THEN
      IF (t.beforeWrite # NIL) OR (t.afterWrite # NIL) OR
        (t.onClose # NIL) OR (t.onSelect # NIL) THEN res := BadArgument
      ELSE t.beforeWrite := beforeWrite; t.afterWrite := afterWrite;
        t.onClose := onClose; t.onSelect := onSelect
      END
    END
  END AttachHooks;

  PROCEDURE DetachHooks*(VAR t: Table);
  BEGIN t.beforeWrite := NIL; t.afterWrite := NIL; t.onClose := NIL; t.onSelect := NIL
  END DetachHooks;

  PROCEDURE Init*(VAR t: Table);
    (*Call once before first use; never on an open table.*)
  BEGIN Raw.Init(t.dbf); Raw.Init(t.dbt); Raw.Init(t.idx); DetachHooks(t);
    t.fieldCount := 0; t.recordCount := 0;
    t.recordSize := 0; t.recordNo := -1; t.flags := {};
    t.headerSize := 0; t.nextBlock := 0; res := OK
  END Init;

  PROCEDURE Close*(VAR t: Table);
    VAR code: INTEGER;
  BEGIN res := OK;
    IF t.onClose # NIL THEN res := t.onClose(t) END;
    IF res = OK THEN
      IF t.dbt.open THEN Raw.Close(t.dbt); IF Drive.res # Drive.OK THEN res := IOError END
      END;
      code := res;
      IF t.dbf.open THEN Raw.Close(t.dbf); IF Drive.res # Drive.OK THEN code := IOError END
      END;
      EXCL(t.flags, LoadedBit); res := code;
      IF res = OK THEN DetachHooks(t) END
    END
  END Close;

  PROCEDURE Create*(VAR t: Table; base: ARRAY OF CHAR; definition: ARRAY OF Field);
    VAR a, m: Raw.Name; b: ARRAY 512 OF BYTE; i, code: INTEGER; memo, madeMemo: BOOLEAN;
      field: FieldPtr;
  BEGIN res := OK; madeMemo := FALSE;
    IF (t.dbf.open) OR (t.dbt.open) THEN res := BadArgument
    ELSE
      Names(base, a, m);
      IF res = OK THEN
        t.fieldCount := LEN(definition);
        IF (t.fieldCount = 0) OR (t.fieldCount > MaxFields) THEN res := Unsupported
        ELSE
          t.recordSize := 1; i := 0;
          WHILE (i < t.fieldCount) & (res = OK) DO
            field := SYSTEM.VAL(FieldPtr, SYSTEM.ADR(t.fields[i]));
            field.name := definition[i].name; field.type := definition[i].type;
            SchemaField(t, i, field, definition[i].length, definition[i].precision); INC(i)
          END;
          IF res = OK THEN
            t.recordCount := 0; t.recordNo := -1; EXCL(t.flags, LoadedBit);
            t.headerSize := 33 + t.fieldCount * 32; memo := FALSE;
            FOR i := 0 TO t.fieldCount-1 DO memo := memo OR (t.fields[i].type = "M") END;
            Raw.Create(t.dbf, a);
            IF ~t.dbf.open THEN res := IOError
            ELSE
              IF memo THEN
                Raw.Create(t.dbt, m);
                IF ~t.dbt.open THEN res := IOError
                ELSE
                  madeMemo := TRUE;
                  Fill(b, 0);
                  b[0] := 1; b[16] := 3; t.nextBlock := 1;
                  WriteAt(t.dbt, 0, b, 512)
                END
              END;
              IF res = OK THEN WriteHeader(t) END;
              i := 0;
              WHILE (i < t.fieldCount) & (res = OK) DO
                FillRange(b, 0, 32, 0);
                PutChars(b, 0, 11, t.fields[i].name);
                b[11] := ORD(t.fields[i].type); b[16] := t.fields[i].length;
                b[17] := t.fields[i].precision;
                WriteAt(t.dbf, 32 + i*32, b, 32); INC(i)
              END;
              IF res = OK THEN b[0] := 0DH; b[1] := 1AH;
                WriteAt(t.dbf, t.headerSize-1, b, 2)
              END;
              IF res # OK THEN
                code := res; Close(t);
                IF res = OK THEN
                  Raw.Delete(a); IF madeMemo THEN Raw.Delete(m) END
                END;
                res := code
              END
            END
          END
        END
      END
    END
  END Create;

  PROCEDURE OpenNamed(VAR t: Table; a: Raw.Name; exact: BOOLEAN);
    VAR m: Raw.Name; b: ARRAY 32 OF BYTE; i, size, code: INTEGER; memo: BOOLEAN; h: HeaderPtr; allocation: MemoAllocationPtr;
      field: FieldPtr;
  BEGIN res := OK;
    IF (t.dbf.open) OR (t.dbt.open) THEN res := BadArgument
    ELSE
      EXCL(t.flags, LoadedBit); t.recordNo := -1;
      IF exact THEN Raw.OpenExact(t.dbf, a) ELSE Raw.Open(t.dbf, a) END;
      IF ~t.dbf.open THEN res := IOError
      ELSE
        IF t.dbf.size < 33 THEN res := Corrupt
        ELSE
          ReadAt(t.dbf, 0, b, 32);
          IF res = OK THEN
            memo := b[0] = 83H;
            IF (b[0] # 3) & ~memo THEN res := Unsupported
            ELSIF b[7] >= 128 THEN res := Unsupported
            ELSE
              h := SYSTEM.VAL(HeaderPtr, SYSTEM.ADR(b));
              t.recordCount := h.count; t.headerSize := h.headerLo + 256*h.headerHi;
              size := h.recordLo + 256*h.recordHi; t.fieldCount := (t.headerSize - 33) DIV 32;
              IF (t.headerSize < 65) OR ((t.headerSize-33) MOD 32 # 0) OR
                (t.fieldCount > MaxFields) OR (size < 1) OR (size > MaxRecord) THEN res := Unsupported
              ELSIF (t.headerSize > t.dbf.size) OR
                (t.recordCount > (t.dbf.size - t.headerSize) DIV size) THEN res := Corrupt
              ELSE
                t.recordSize := 1; i := 0;
                WHILE (i < t.fieldCount) & (res = OK) DO
                  ReadAt(t.dbf, 32+i*32, b, 32);
                  IF res = OK THEN
                    field := SYSTEM.VAL(FieldPtr, SYSTEM.ADR(t.fields[i]));
                    GetChars(b, 0, 11, field.name); field.type := CHR(b[11]);
                    SchemaField(t, i, field, b[16], b[17])
                  END; INC(i)
                END;
                IF res = OK THEN
                  IF t.recordSize # size THEN res := Corrupt
                  ELSE
                    ReadAt(t.dbf, t.headerSize-1, b, 1);
                    IF res = OK THEN
                      IF b[0] # 0DH THEN res := Corrupt END
                    END
                  END
                END;
                IF res = OK THEN
                  FOR i := 0 TO t.fieldCount-1 DO
                    IF (t.fields[i].type = "M") & ~memo THEN res := Corrupt END
                  END;
                  IF memo & (res = OK) THEN
                    m := t.dbf.name; i := 0;
                    WHILE m[i] # 0X DO INC(i) END;
                    IF m[i-1] = "f" THEN m[i-1] := "t" ELSE m[i-1] := "T" END;
                    Raw.OpenExact(t.dbt, m);
                    IF ~t.dbt.open THEN res := IOError
                    ELSIF (t.dbt.size < 512) OR (t.dbt.size MOD 512 # 0) THEN res := Corrupt
                    ELSE
                      ReadAt(t.dbt, 0, b, 4);
                      IF res = OK THEN
                        IF b[3] >= 128 THEN res := Corrupt
                        ELSE allocation := SYSTEM.VAL(MemoAllocationPtr, SYSTEM.ADR(b));
                          t.nextBlock := allocation.next;
                          IF (t.nextBlock < 1) OR (t.nextBlock > t.dbt.size DIV 512) THEN res := Corrupt
                          ELSE t.nextBlock := t.dbt.size DIV 512 END
                        END
                      END
                    END
                  END
                END
              END
            END
          END
        END;
        IF res # OK THEN code := res; Close(t); res := code END
      END
    END
  END OpenNamed;

  PROCEDURE Open*(VAR t: Table; base: ARRAY OF CHAR);
    VAR a, m: Raw.Name;
  BEGIN
    Names(base, a, m);
    IF res = OK THEN OpenNamed(t, a, FALSE) END
  END Open;

  PROCEDURE OpenFile*(VAR t: Table; name: Raw.Name);
    (*Exact on-disk filename, including a case-insensitive .dbf extension.*)
    VAR n: INTEGER;
  BEGIN
    n := 0; WHILE (n < LEN(name)) & (name[n] # 0X) DO INC(n) END;
    IF (n > 4) & (n < LEN(name)) & (name[n-4] = ".") &
       (Upper(name[n-3]) = "D") & (Upper(name[n-2]) = "B") & (Upper(name[n-1]) = "F") THEN
      OpenNamed(t, name, TRUE)
    ELSE res := BadArgument
    END
  END OpenFile;


  PROCEDURE Blank*(VAR t: Table);
  BEGIN Ready(t);
    IF res = OK THEN
      FillRange(t.data, 0, t.recordSize, 20H);
      t.recordNo := t.recordCount; EXCL(t.flags, DeletedBit); INCL(t.flags, LoadedBit);
      IF t.onSelect # NIL THEN t.onSelect(t) END
    END
  END Blank;

  PROCEDURE SetDeleted*(VAR t: Table; deleted: BOOLEAN);
  BEGIN Ready(t);
    IF res = OK THEN
      IF ~(LoadedBit IN t.flags) THEN res := NoRecord
      ELSIF deleted THEN INCL(t.flags, DeletedBit)
      ELSE EXCL(t.flags, DeletedBit)
      END
    END
  END SetDeleted;

  PROCEDURE WriteRecord*(VAR t: Table);
    VAR endpos: INTEGER; b: ARRAY 1 OF BYTE;
  BEGIN Ready(t);
    IF res = OK THEN
      IF ~(LoadedBit IN t.flags) THEN res := NoRecord
      ELSIF t.recordCount >= (7FFFFFFFH - t.headerSize - 1) DIV t.recordSize THEN res := Overflow
      ELSE
        IF t.beforeWrite # NIL THEN res := t.beforeWrite(t) END;
        IF res = OK THEN
          t.data[0] := 20H; IF DeletedBit IN t.flags THEN t.data[0] := 2AH END;
          WriteAt(t.dbf, t.headerSize+t.recordNo*t.recordSize, t.data, t.recordSize);
          IF res = OK THEN
            IF t.recordNo = t.recordCount THEN
              endpos := t.headerSize+(t.recordCount+1)*t.recordSize; b[0] := 1AH;
              WriteAt(t.dbf, endpos, b, 1);
              IF res = OK THEN INC(t.recordCount) END
            END;
            IF res = OK THEN WriteHeader(t) END
          END;
          IF (res = OK) & (t.afterWrite # NIL) THEN res := t.afterWrite(t) END
        END
      END
    END
  END WriteRecord;

  PROCEDURE Sync*(VAR t: Table);
  BEGIN Ready(t);
    IF res = OK THEN Drive.Sync(); IF Drive.res # Drive.OK THEN res := IOError END
    END
  END Sync;

  PROCEDURE ClearField*(VAR t: Table; index: INTEGER);
  BEGIN Ready(t);
    IF res = OK THEN
      IF ~(LoadedBit IN t.flags) THEN res := NoRecord
      ELSIF (index < 0) OR (index >= t.fieldCount) THEN res := BadArgument
      ELSE FillRange(t.data, t.offsets[index], t.fields[index].length, 20H)
      END
    END
  END ClearField;

  PROCEDURE Bounds(VAR t: Table; index: INTEGER; VAR lo, hi: INTEGER);
  BEGIN lo := t.offsets[index]; hi := lo+t.fields[index].length;
    WHILE (lo < hi) & (t.data[lo] = 20H) DO INC(lo) END;
    WHILE (hi > lo) & (t.data[hi-1] = 20H) DO DEC(hi) END
  END Bounds;

  PROCEDURE ReadString*(VAR t: Table; index: INTEGER; VAR text: ARRAY OF CHAR);
    VAR lo, hi: INTEGER;
  BEGIN Check(t, index, "C");
    IF res = OK THEN
      lo := t.offsets[index]; hi := lo+t.fields[index].length;
      WHILE (hi > lo) & (t.data[hi-1] = 20H) DO DEC(hi) END;
      IF LEN(text) <= hi-lo THEN res := BufferSmall
      ELSE GetChars(t.data, lo, hi-lo, text); text[hi-lo] := 0X END
    END
  END ReadString;

  PROCEDURE TextLength(text: ARRAY OF CHAR): INTEGER;
    VAR n: INTEGER;
  BEGIN n := 0; WHILE text[n] # 0X DO INC(n) END
    RETURN n
  END TextLength;

  PROCEDURE WriteString*(VAR t: Table; index: INTEGER; text: ARRAY OF CHAR);
    VAR n, off: INTEGER;
  BEGIN Check(t, index, "C");
    IF res = OK THEN
      n := TextLength(text);
      IF n > t.fields[index].length THEN res := Overflow
      ELSE ClearField(t, index); off := t.offsets[index];
        PutChars(t.data, off, n, text)
      END
    END
  END WriteString;

  PROCEDURE ReadBoolean*(VAR t: Table; index: INTEGER; VAR value: BOOLEAN);
    VAR ch: CHAR;
  BEGIN Check(t, index, "L");
    IF res = OK THEN
      ch := Upper(CHR(t.data[t.offsets[index]]));
      IF (ch = "T") OR (ch = "Y") THEN value := TRUE
      ELSIF (ch = "F") OR (ch = "N") THEN value := FALSE
      ELSIF (ch = "?") OR (ch = " ") THEN res := Empty ELSE res := Corrupt END
    END
  END ReadBoolean;

  PROCEDURE WriteBoolean*(VAR t: Table; index: INTEGER; value: BOOLEAN);
  BEGIN Check(t, index, "L");
    IF res = OK THEN
      IF value THEN t.data[t.offsets[index]] := ORD("T") ELSE t.data[t.offsets[index]] := ORD("F") END
    END
  END WriteBoolean;

  PROCEDURE ReadDate*(VAR t: Table; index: INTEGER; VAR date: DateTime.Date);
    VAR text: ARRAY 9 OF CHAR; lo, hi: INTEGER;
  BEGIN Check(t, index, "D");
    IF res = OK THEN
      Bounds(t, index, lo, hi);
      IF lo = hi THEN res := Empty
      ELSE GetChars(t.data, t.offsets[index], 8, text);
        text[8] := 0X; IF ~DateTime.ParseDate(text, date) THEN res := Corrupt END
      END
    END
  END ReadDate;

  PROCEDURE WriteDate*(VAR t: Table; index: INTEGER; date: DateTime.Date);
    VAR text: ARRAY 9 OF CHAR;
  BEGIN Check(t, index, "D");
    IF res = OK THEN
      IF ~DateTime.FormatDate(date, text) THEN res := BadArgument
      ELSE PutChars(t.data, t.offsets[index], 8, text)
      END
    END
  END WriteDate;

  PROCEDURE ParseInt(VAR t: Table; lo, hi: INTEGER; VAR value: INTEGER);
    VAR n, digit, limit, last: INTEGER; negative: BOOLEAN;
  BEGIN n := 0; negative := FALSE;
    IF lo = hi THEN res := Empty
    ELSE
      IF (t.data[lo] = ORD("-")) OR (t.data[lo] = ORD("+")) THEN
        negative := t.data[lo] = ORD("-"); INC(lo)
      END;
      IF lo = hi THEN res := Corrupt END;
      limit := -214748364; last := 7; IF negative THEN last := 8 END;
      WHILE (lo < hi) & (res = OK) DO
        digit := t.data[lo] - ORD("0");
        IF (digit < 0) OR (digit > 9) THEN res := Corrupt
        ELSIF (n < limit) OR ((n = limit) & (digit > last)) THEN res := Overflow
        ELSE n := n*10-digit END; INC(lo)
      END;
      IF res = OK THEN IF negative THEN value := n ELSE value := -n END
      END
    END
  END ParseInt;

  PROCEDURE ReadInteger*(VAR t: Table; index: INTEGER; VAR value: INTEGER);
    VAR lo, hi: INTEGER;
  BEGIN Check(t, index, "N");
    IF res = OK THEN
      IF t.fields[index].precision # 0 THEN res := WrongType
      ELSE Bounds(t, index, lo, hi); ParseInt(t, lo, hi, value) END
    END
  END ReadInteger;

  PROCEDURE IntText(n: INTEGER; VAR text: ARRAY OF CHAR; VAR length: INTEGER);
    VAR i, j: INTEGER; negative: BOOLEAN; ch: CHAR;
  BEGIN negative := n < 0; IF n > 0 THEN n := -n END; i := 0;
    REPEAT text[i] := CHR(48 + (-(n+1) MOD 10 + 1) MOD 10);
      n := (n + ORD(text[i])-48) DIV 10; INC(i)
    UNTIL n = 0;
    IF negative THEN text[i] := "-"; INC(i) END;
    length := i; j := 0; DEC(i);
    WHILE j < i DO ch := text[j]; text[j] := text[i]; text[i] := ch; INC(j); DEC(i) END
  END IntText;

  PROCEDURE PutText(VAR t: Table; index: INTEGER; text: ARRAY OF CHAR; n: INTEGER);
    VAR off: INTEGER;
  BEGIN IF n > t.fields[index].length THEN res := Overflow
    ELSE ClearField(t, index); off := t.offsets[index]+t.fields[index].length-n;
      PutChars(t.data, off, n, text)
    END
  END PutText;

  PROCEDURE WriteInteger*(VAR t: Table; index, value: INTEGER);
    VAR text: ARRAY 12 OF CHAR; n: INTEGER;
  BEGIN Check(t, index, "N");
    IF res = OK THEN
      IF t.fields[index].precision # 0 THEN res := WrongType
      ELSE IntText(value, text, n); PutText(t, index, text, n) END
    END
  END WriteInteger;

  PROCEDURE ReadReal*(VAR t: Table; index: INTEGER; VAR value: REAL);
    VAR lo, hi, digits, fractions, digit: INTEGER; n, scale: REAL; negative, point: BOOLEAN;
  BEGIN Check(t, index, "N");
    IF res = OK THEN
      IF t.fields[index].precision = 0 THEN res := WrongType
      ELSE Bounds(t, index, lo, hi); n := 0.0; scale := 1.0; negative := FALSE; point := FALSE;
        digits := 0; fractions := 0;
        IF lo = hi THEN res := Empty
        ELSE
          IF (t.data[lo] = ORD("-")) OR (t.data[lo] = ORD("+")) THEN
            negative := t.data[lo] = ORD("-"); INC(lo)
          END;
          WHILE (lo < hi) & (res = OK) DO
            digit := t.data[lo] - 48;
            IF (t.data[lo] = ORD(".")) & ~point THEN point := TRUE
            ELSIF (digit >= 0) & (digit <= 9) THEN
              n := n*10.0+FLT(digit); INC(digits); IF point THEN scale := scale*10.0; INC(fractions) END
            ELSE res := Corrupt END; INC(lo)
          END;
          IF (digits = 0) OR (fractions > t.fields[index].precision) THEN res := Corrupt END;
          IF res = OK THEN n := n/scale; IF negative THEN n := -n END; value := n END
        END
      END
    END
  END ReadReal;

  PROCEDURE WriteReal*(VAR t: Table; index: INTEGER; value: REAL);
    (*Decimal digit extraction avoids scaling into a 32-bit INTEGER.*)
    VAR text: ARRAY 24 OF CHAR; n, i, k, digit, whole: INTEGER; x, scale, round: REAL; negative: BOOLEAN;
  BEGIN Check(t, index, "N");
    IF res = OK THEN
      k := t.fields[index].precision;
      IF k = 0 THEN res := WrongType
      ELSIF ~(value = value) OR (value > 1.0E20) OR (value < -1.0E20) THEN res := Overflow
      ELSE negative := value < 0.0; x := ABS(value); scale := 1.0; round := 0.5;
        FOR i := 1 TO k DO round := round/10.0 END;
        x := x+round; n := 0;
        IF negative THEN text[n] := "-"; INC(n) END;
        whole := 1;
        WHILE (scale*10.0 <= x) & (whole < 21) DO scale := scale*10.0; INC(whole) END;
        IF n+whole+1+k > t.fields[index].length THEN res := Overflow
        ELSE
          FOR i := 1 TO whole DO
            digit := FLOOR(x/scale); IF digit > 9 THEN digit := 9 END;
            text[n] := CHR(48+digit); INC(n); x := x-FLT(digit)*scale; scale := scale/10.0
          END;
          text[n] := "."; INC(n);
          FOR i := 1 TO k DO
            x := x*10.0; digit := FLOOR(x); IF digit > 9 THEN digit := 9 END;
            text[n] := CHR(48+digit); INC(n); x := x-FLT(digit)
          END;
          PutText(t, index, text, n)
        END
      END
    END
  END WriteReal;

  PROCEDURE ReadMemo*(VAR t: Table; index: INTEGER; VAR text: ARRAY OF CHAR);
    VAR lo, hi, block, n: INTEGER; ch, previous: BYTE; done: BOOLEAN;
  BEGIN Check(t, index, "M");
    IF res = OK THEN
      Bounds(t, index, lo, hi);
      IF LEN(text) = 0 THEN res := BufferSmall
      ELSIF lo = hi THEN text[0] := 0X
      ELSE
        ParseInt(t, lo, hi, block);
        IF res = OK THEN
          IF block = 0 THEN text[0] := 0X
          ELSIF (block < 1) OR (block >= t.nextBlock) THEN res := Corrupt
          ELSE Raw.Seek(t.dbt, block*512);
            IF Drive.res = Drive.OK THEN
              n := 0; previous := 0; done := FALSE;
              WHILE ~done & (res = OK) DO
                IF ~F.ReadByte(t.dbt, ch) THEN res := Corrupt
                ELSIF (previous = 1AH) & (ch = 1AH) THEN done := TRUE
                ELSE
                  IF previous = 1AH THEN
                    IF n >= LEN(text)-1 THEN res := BufferSmall ELSE text[n] := 1AX; INC(n) END
                  END;
                  IF (ch # 1AH) & (res = OK) THEN
                    IF n >= LEN(text)-1 THEN res := BufferSmall ELSE text[n] := CHR(ch); INC(n) END
                  END;
                  previous := ch
                END
              END;
              text[n] := 0X
            ELSE res := IOError END
          END
        END
      END
    END
  END ReadMemo;

  PROCEDURE WriteMemo*(VAR t: Table; index: INTEGER; text: ARRAY OF CHAR);
    VAR b: ARRAY 512 OF BYTE; ptr: ARRAY 12 OF CHAR; n, blocks, start, i, j, count, length, next: INTEGER; allocation: MemoAllocationPtr;
  BEGIN Check(t, index, "M");
    IF res = OK THEN
      n := TextLength(text); i := 0;
      IF (n > 0) & (text[n-1] = 1AX) THEN res := BadArgument END;
      WHILE (i+1 < n) & (res = OK) DO
        IF (text[i] = 1AX) & (text[i+1] = 1AX) THEN res := BadArgument END; INC(i)
      END;
      IF res = OK THEN
        IF n = 0 THEN ClearField(t, index)
        ELSE blocks := (n+2+511) DIV 512; start := t.nextBlock;
          IF blocks > 7FFFFFFFH DIV 512 - start THEN res := Overflow
          ELSE
            (*Append data before publishing its allocation and record pointer.*)
            next := start+blocks; i := 0;
            WHILE (i < blocks) & (res = OK) DO
              FOR j := 0 TO 511 DO
                count := i*512+j;
                IF count < n THEN b[j] := ORD(text[count])
                ELSIF count < n+2 THEN b[j] := 1AH ELSE b[j] := 0 END
              END;
              WriteAt(t.dbt, (start+i)*512, b, 512); INC(i)
            END;
            IF res = OK THEN
              allocation := SYSTEM.VAL(MemoAllocationPtr, SYSTEM.ADR(b));
              allocation.next := next; WriteAt(t.dbt, 0, b, 4);
              IF res = OK THEN t.nextBlock := next;
                IntText(start, ptr, length); PutText(t, index, ptr, length)
              END
            END
          END
        END
      END
    END
  END WriteMemo;

BEGIN
  ASSERT(SYSTEM.SIZE(Header) = SYSTEM.SIZE(HeaderBytes));
  ASSERT(SYSTEM.SIZE(MemoAllocation) = 4);
  ASSERT(SYSTEM.SIZE(FieldNameBytes) = SYSTEM.SIZE(FieldName));
  ASSERT(SYSTEM.SIZE(FieldDesc) = 16);
  res := OK
END DBF.
