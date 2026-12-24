MODULE DBF;
  IMPORT F := FlatFiles, Drive := FlatDrive, DateTime;
  CONST
    MaxFields* = 128; MaxRecord* = 4000; MaxKey* = 100;
    IndexHeader = 32; IndexEntry = 108;
    OK* = 0; IOError* = 1; BadArgument* = 2; Closed* = 3;
    Corrupt* = 4; Unsupported* = 5; WrongType* = 6; NoRecord* = 7;
    Empty* = 8; Overflow* = 9; BufferSmall* = 10; NotFound* = 11;
    StaleIndex* = 12; NoIndex* = 13;
  TYPE
    FieldName* = ARRAY 11 OF CHAR;
    Field* = RECORD
      name*: FieldName;
      type*: CHAR;
      length*, precision*: INTEGER
    END;
    Definition* = ARRAY MaxFields OF Field;
    Table* = RECORD
      fields*: Definition;
      fieldCount*, recordCount*, recordSize*, recordNo*: INTEGER;
      deleted*: BOOLEAN;
      dbf, dbt, idx: F.File;
      indexName: F.Name;
      indexCount*, indexPos*: INTEGER;
      indexValid: BOOLEAN;
      keyProc: PROCEDURE(VAR table: Table; VAR key: ARRAY OF CHAR);
      offsets: ARRAY MaxFields OF INTEGER;
      headerSize, nextBlock: INTEGER;
      loaded: BOOLEAN;
      data: ARRAY MaxRecord OF BYTE
    END;
    Key* = ARRAY MaxKey+1 OF CHAR;
    KeyProc* = PROCEDURE(VAR table: Table; VAR key: ARRAY OF CHAR);
  VAR res*: INTEGER;

  PROCEDURE Init*(VAR t: Table);
    (*Call once before first use; never on an open table.*)
  BEGIN t.dbf := NIL; t.dbt := NIL; t.idx := NIL; t.keyProc := NIL;
    t.indexName := ""; t.indexCount := 0; t.indexPos := -1; t.indexValid := FALSE; t.fieldCount := 0; t.recordCount := 0;
    t.recordSize := 0; t.recordNo := -1; t.loaded := FALSE; t.deleted := FALSE;
    t.headerSize := 0; t.nextBlock := 0; res := OK
  END Init;

  PROCEDURE Upper(ch: CHAR): CHAR;
  BEGIN IF (ch >= "a") & (ch <= "z") THEN ch := CHR(ORD(ch) - 32) END
    RETURN ch
  END Upper;

  PROCEDURE Same(a, b: ARRAY OF CHAR): BOOLEAN;
    VAR i: INTEGER; x, y: CHAR; equal, done: BOOLEAN;
  BEGIN i := 0; equal := TRUE; done := FALSE;
    WHILE equal & ~done DO
      x := 0X; y := 0X;
      IF i < LEN(a) THEN x := Upper(a[i]) END;
      IF i < LEN(b) THEN y := Upper(b[i]) END;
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

  PROCEDURE GetLE(b: ARRAY OF BYTE; off, count: INTEGER): INTEGER;
    VAR i, n: INTEGER;
  BEGIN n := 0;
    FOR i := count - 1 TO 0 BY -1 DO n := n * 256 + b[off + i] END
    RETURN n
  END GetLE;

  PROCEDURE PutLE(VAR b: ARRAY OF BYTE; off, count, n: INTEGER);
    VAR i: INTEGER;
  BEGIN FOR i := 0 TO count - 1 DO b[off + i] := n MOD 256; n := n DIV 256 END
  END PutLE;

  PROCEDURE ReadAt(f: F.File; pos: INTEGER; VAR b: ARRAY OF BYTE; n: INTEGER): BOOLEAN;
    VAR good: BOOLEAN;
  BEGIN good := FALSE;
    IF F.Seek(f, pos) THEN good := F.Read(f, b, n) = n END;
    IF ~good THEN res := IOError END
    RETURN good
  END ReadAt;

  PROCEDURE WriteAt(f: F.File; pos: INTEGER; b: ARRAY OF BYTE; n: INTEGER): BOOLEAN;
    VAR good: BOOLEAN;
  BEGIN good := FALSE;
    IF F.Seek(f, pos) THEN good := F.Write(f, b, n) = n END;
    IF ~good THEN res := IOError END
    RETURN good
  END WriteAt;

  PROCEDURE Ready(VAR t: Table): BOOLEAN;
  BEGIN res := OK; IF t.dbf = NIL THEN res := Closed END
    RETURN res = OK
  END Ready;

  PROCEDURE Check(VAR t: Table; index: INTEGER; kind: CHAR): BOOLEAN;
  BEGIN
    IF Ready(t) THEN
      IF ~t.loaded THEN res := NoRecord
      ELSIF (index < 0) OR (index >= t.fieldCount) THEN res := BadArgument
      ELSIF t.fields[index].type # kind THEN res := WrongType
      END
    END
    RETURN res = OK
  END Check;

  PROCEDURE Names(base: ARRAY OF CHAR; VAR dbf, dbt: F.Name): BOOLEAN;
    VAR i: INTEGER;
  BEGIN i := 0; res := OK;
    WHILE (i < LEN(base)) & (base[i] # 0X) DO INC(i) END;
    IF (i = 0) OR (i > LEN(dbf) - 5) THEN res := BadArgument
    ELSE
      dbf := base; dbt := base;
      dbf[i] := "."; dbf[i+1] := "D"; dbf[i+2] := "B"; dbf[i+3] := "F"; dbf[i+4] := 0X;
      dbt[i] := "."; dbt[i+1] := "D"; dbt[i+2] := "B"; dbt[i+3] := "T"; dbt[i+4] := 0X
    END
    RETURN res = OK
  END Names;

  PROCEDURE IndexName(VAR t: Table; name: ARRAY OF CHAR);
    VAR i: INTEGER;
  BEGIN t.indexName := name; i := 0;
    WHILE t.indexName[i] # 0X DO INC(i) END;
    t.indexName[i-3] := "I"; t.indexName[i-2] := "D"; t.indexName[i-1] := "X"
  END IndexName;

  PROCEDURE Schema(VAR t: Table): BOOLEAN;
    VAR i, j, k, n: INTEGER; ch: CHAR;
  BEGIN t.recordSize := 1;
    IF (t.fieldCount < 1) OR (t.fieldCount > MaxFields) THEN res := Unsupported END;
    i := 0;
    WHILE (i < t.fieldCount) & (res = OK) DO
      k := 0;
      WHILE (k < 11) & (t.fields[i].name[k] # 0X) DO
        ch := Upper(t.fields[i].name[k]); t.fields[i].name[k] := ch;
        IF ~(((ch >= "A") & (ch <= "Z")) OR (ch = "_") OR
          ((k > 0) & (ch >= "0") & (ch <= "9"))) THEN res := BadArgument END;
        INC(k)
      END;
      IF (k = 0) OR (k > 10) THEN res := BadArgument
      ELSE FOR j := k TO 10 DO t.fields[i].name[j] := 0X END
      END;
      FOR j := 0 TO i - 1 DO
        IF Same(t.fields[i].name, t.fields[j].name) THEN res := BadArgument END
      END;
      ch := t.fields[i].type; n := t.fields[i].length; k := t.fields[i].precision;
      IF ch = "C" THEN
        IF (n < 1) OR (n > 254) OR (k # 0) THEN res := BadArgument END
      ELSIF ch = "N" THEN
        IF (n < 1) OR (n > 20) OR (k < 0) OR (k > 15) OR
          ((k > 0) & (k + 2 > n)) THEN res := BadArgument END
      ELSIF ch = "L" THEN IF (n # 1) OR (k # 0) THEN res := BadArgument END
      ELSIF ch = "D" THEN IF (n # 8) OR (k # 0) THEN res := BadArgument END
      ELSIF ch = "M" THEN IF (n # 10) OR (k # 0) THEN res := BadArgument END
      ELSE res := Unsupported
      END;
      t.offsets[i] := t.recordSize; INC(t.recordSize, n); INC(i)
    END;
    IF t.recordSize > MaxRecord THEN res := Unsupported END
    RETURN res = OK
  END Schema;

  PROCEDURE Stamp(VAR b: ARRAY OF BYTE);
    VAR text: ARRAY DateTime.ISOSize OF CHAR; year: INTEGER;
  BEGIN DateTime.Now(text);
    year := (ORD(text[0])-48)*1000 + (ORD(text[1])-48)*100 +
      (ORD(text[2])-48)*10 + ORD(text[3])-48;
    b[1] := (year - 1900) MOD 256;
    b[2] := (ORD(text[5])-48)*10 + ORD(text[6])-48;
    b[3] := (ORD(text[8])-48)*10 + ORD(text[9])-48
  END Stamp;

  PROCEDURE Header(VAR t: Table): BOOLEAN;
    VAR b: ARRAY 32 OF BYTE; i: INTEGER;
  BEGIN FOR i := 0 TO 31 DO b[i] := 0 END;
    b[0] := 3; IF t.dbt # NIL THEN b[0] := 83H END; Stamp(b);
    PutLE(b, 4, 4, t.recordCount); PutLE(b, 8, 2, t.headerSize);
    PutLE(b, 10, 2, t.recordSize)
    RETURN WriteAt(t.dbf, 0, b, 32)
  END Header;

  PROCEDURE Close*(VAR t: Table): BOOLEAN;
    VAR code: INTEGER;
  BEGIN res := OK;
    IF t.idx # NIL THEN F.Close(t.idx); IF Drive.res # Drive.OK THEN res := IOError END END;
    t.keyProc := NIL; t.indexValid := FALSE; t.indexPos := -1;
    IF t.dbt # NIL THEN F.Close(t.dbt); IF Drive.res # Drive.OK THEN res := IOError END END;
    code := res;
    IF t.dbf # NIL THEN F.Close(t.dbf); IF Drive.res # Drive.OK THEN code := IOError END END;
    t.loaded := FALSE; res := code
    RETURN res = OK
  END Close;

  PROCEDURE Create*(VAR t: Table; base: ARRAY OF CHAR; definition: ARRAY OF Field): BOOLEAN;
    VAR a, m: F.Name; b: ARRAY 512 OF BYTE; i, j, code: INTEGER; memo, good, madeMemo: BOOLEAN;
  BEGIN res := OK; good := FALSE; madeMemo := FALSE;
    IF (t.dbf # NIL) OR (t.dbt # NIL) THEN res := BadArgument
    ELSIF Names(base, a, m) THEN
      IndexName(t, a);
      t.fieldCount := LEN(definition);
      IF t.fieldCount > MaxFields THEN res := Unsupported
      ELSE
        FOR i := 0 TO t.fieldCount-1 DO
          t.fields[i].name := definition[i].name;
          t.fields[i].type := definition[i].type;
          t.fields[i].length := definition[i].length;
          t.fields[i].precision := definition[i].precision
        END;
        IF Schema(t) THEN
          t.recordCount := 0; t.recordNo := -1; t.loaded := FALSE;
          t.headerSize := 33 + t.fieldCount * 32; memo := FALSE;
          FOR i := 0 TO t.fieldCount-1 DO memo := memo OR (t.fields[i].type = "M") END;
          t.dbf := F.Create(a);
          IF t.dbf = NIL THEN res := IOError
          ELSE
            IF memo THEN
              t.dbt := F.Create(m);
              IF t.dbt = NIL THEN res := IOError
              ELSE
                madeMemo := TRUE;
                FOR i := 0 TO 511 DO b[i] := 0 END;
                b[0] := 1; b[16] := 3; t.nextBlock := 1;
                good := WriteAt(t.dbt, 0, b, 512)
              END
            END;
            IF res = OK THEN good := Header(t) END;
            i := 0;
            WHILE (i < t.fieldCount) & (res = OK) DO
              FOR j := 0 TO 31 DO b[j] := 0 END;
              FOR j := 0 TO 10 DO b[j] := ORD(t.fields[i].name[j]) END;
              b[11] := ORD(t.fields[i].type); b[16] := t.fields[i].length;
              b[17] := t.fields[i].precision;
              good := WriteAt(t.dbf, 32 + i*32, b, 32); INC(i)
            END;
            IF res = OK THEN b[0] := 0DH; b[1] := 1AH;
              good := WriteAt(t.dbf, t.headerSize-1, b, 2)
            END;
            IF res # OK THEN
              code := res; good := Close(t);
              IF good THEN
                good := F.Delete(a); IF madeMemo THEN good := F.Delete(m) END
              END;
              res := code
            END
          END
        END
      END
    END
    RETURN res = OK
  END Create;

  PROCEDURE Open*(VAR t: Table; base: ARRAY OF CHAR): BOOLEAN;
    VAR a, m: F.Name; b: ARRAY 32 OF BYTE; i, j, size, code: INTEGER; memo, good: BOOLEAN;
  BEGIN res := OK;
    IF (t.dbf # NIL) OR (t.dbt # NIL) THEN res := BadArgument
    ELSIF Names(base, a, m) THEN
      IndexName(t, a);
      t.loaded := FALSE; t.recordNo := -1; t.dbf := F.Open(a);
      IF t.dbf = NIL THEN res := IOError
      ELSE
        IF t.dbf.size < 33 THEN res := Corrupt
        ELSIF ReadAt(t.dbf, 0, b, 32) THEN
          memo := b[0] = 83H;
          IF (b[0] # 3) & ~memo THEN res := Unsupported
          ELSIF b[7] >= 128 THEN res := Unsupported
          ELSE
            t.recordCount := GetLE(b, 4, 4); t.headerSize := GetLE(b, 8, 2);
            size := GetLE(b, 10, 2); t.fieldCount := (t.headerSize - 33) DIV 32;
            IF (t.headerSize < 65) OR ((t.headerSize-33) MOD 32 # 0) OR
              (t.fieldCount > MaxFields) OR (size < 1) OR (size > MaxRecord) THEN res := Unsupported
            ELSIF (t.headerSize > t.dbf.size) OR
              (t.recordCount > (t.dbf.size - t.headerSize) DIV size) THEN res := Corrupt
            ELSE
              i := 0;
              WHILE (i < t.fieldCount) & (res = OK) DO
                IF ReadAt(t.dbf, 32+i*32, b, 32) THEN
                  FOR j := 0 TO 10 DO t.fields[i].name[j] := CHR(b[j]) END;
                  t.fields[i].type := CHR(b[11]); t.fields[i].length := b[16];
                  t.fields[i].precision := b[17]
                END; INC(i)
              END;
              IF res = OK THEN
                IF Schema(t) THEN
                  IF t.recordSize # size THEN res := Corrupt
                  ELSIF ReadAt(t.dbf, t.headerSize-1, b, 1) THEN
                    IF b[0] # 0DH THEN res := Corrupt END
                  END
                END
              END;
              IF res = OK THEN
                FOR i := 0 TO t.fieldCount-1 DO
                  IF (t.fields[i].type = "M") & ~memo THEN res := Corrupt END
                END;
                IF memo & (res = OK) THEN
                  t.dbt := F.Open(m);
                  IF t.dbt = NIL THEN res := IOError
                  ELSIF (t.dbt.size < 512) OR (t.dbt.size MOD 512 # 0) THEN res := Corrupt
                  ELSIF ReadAt(t.dbt, 0, b, 4) THEN
                    IF b[3] >= 128 THEN res := Corrupt
                    ELSE t.nextBlock := GetLE(b, 0, 4);
                      IF (t.nextBlock < 1) OR (t.nextBlock > t.dbt.size DIV 512) THEN res := Corrupt
                      ELSE t.nextBlock := t.dbt.size DIV 512 END
                    END
                  END
                END
              END
            END
          END
        END;
        IF res # OK THEN code := res; good := Close(t); res := code END
      END
    END
    RETURN res = OK
  END Open;

  PROCEDURE ReadRecord*(VAR t: Table; number: INTEGER): BOOLEAN;
  BEGIN
    IF Ready(t) THEN
      IF (number < 0) OR (number >= t.recordCount) THEN res := NoRecord
      ELSE
        t.loaded := FALSE;
        IF ReadAt(t.dbf, t.headerSize + number*t.recordSize, t.data, t.recordSize) THEN
          IF (t.data[0] # 20H) & (t.data[0] # 2AH) THEN res := Corrupt
          ELSE t.recordNo := number; t.deleted := t.data[0] = 2AH; t.loaded := TRUE; t.indexPos := -1 END
        END
      END
    END
    RETURN res = OK
  END ReadRecord;

  PROCEDURE Blank*(VAR t: Table): BOOLEAN;
    VAR i: INTEGER;
  BEGIN IF Ready(t) THEN
      FOR i := 0 TO t.recordSize-1 DO t.data[i] := 20H END;
      t.recordNo := t.recordCount; t.deleted := FALSE; t.loaded := TRUE; t.indexPos := -1
    END
    RETURN res = OK
  END Blank;

  PROCEDURE SetDeleted*(VAR t: Table; deleted: BOOLEAN): BOOLEAN;
  BEGIN IF Ready(t) THEN
      IF ~t.loaded THEN res := NoRecord ELSE t.deleted := deleted END
    END
    RETURN res = OK
  END SetDeleted;

  PROCEDURE IndexHeaderWrite(VAR t: Table; clean: BOOLEAN): BOOLEAN;
    VAR b: ARRAY IndexHeader OF BYTE; i: INTEGER;
  BEGIN FOR i := 0 TO IndexHeader-1 DO b[i] := 0 END;
    b[0] := ORD("I"); b[1] := ORD("D"); b[2] := ORD("X"); b[3] := ORD("1");
    IF ~clean THEN b[4] := 1 END;
    PutLE(b, 8, 4, t.indexCount); PutLE(b, 12, 4, t.recordCount);
    PutLE(b, 16, 4, t.recordSize); PutLE(b, 20, 4, t.headerSize)
    RETURN WriteAt(t.idx, 0, b, IndexHeader)
  END IndexHeaderWrite;

  PROCEDURE IndexRead(VAR t: Table; pos: INTEGER; VAR b: ARRAY OF BYTE): BOOLEAN;
    VAR i: INTEGER;
  BEGIN
    IF ReadAt(t.idx, IndexHeader+pos*IndexEntry, b, IndexEntry) THEN
      i := 0; WHILE (i <= MaxKey) & (b[i] # 0) DO INC(i) END;
      IF (i > MaxKey) OR (b[107] >= 128) THEN res := Corrupt
      ELSIF GetLE(b, 104, 4) >= t.recordCount THEN res := Corrupt END
    END
    RETURN res = OK
  END IndexRead;

  PROCEDURE Compare(key: ARRAY OF CHAR; b: ARRAY OF BYTE): INTEGER;
    VAR i, order: INTEGER;
  BEGIN i := 0;
    WHILE (i < MaxKey) & (key[i] # 0X) & (ORD(key[i]) = b[i]) DO INC(i) END;
    order := ORD(key[i])-b[i]
    RETURN order
  END Compare;

  PROCEDURE MakeKey(VAR t: Table; VAR key: Key): BOOLEAN;
    VAR i: INTEGER;
  BEGIN FOR i := 0 TO MaxKey DO key[i] := 0FFX END;
    t.keyProc(t, key);
    IF res = OK THEN
      i := 0; WHILE (i <= MaxKey) & (key[i] # 0X) DO INC(i) END;
      IF i > MaxKey THEN res := Overflow END
    END
    RETURN res = OK
  END MakeKey;

  PROCEDURE LowerBound(VAR t: Table; key: ARRAY OF CHAR; number: INTEGER): INTEGER;
    VAR lo, hi, mid, order: INTEGER; b: ARRAY IndexEntry OF BYTE;
  BEGIN lo := 0; hi := t.indexCount;
    WHILE (lo < hi) & (res = OK) DO
      mid := lo+(hi-lo) DIV 2;
      IF IndexRead(t, mid, b) THEN
        order := Compare(key, b);
        IF (order > 0) OR ((order = 0) & (number > GetLE(b, 104, 4))) THEN lo := mid+1
        ELSE hi := mid END
      END
    END
    RETURN lo
  END LowerBound;

  PROCEDURE IndexInsert(VAR t: Table; key: Key; number: INTEGER): BOOLEAN;
    VAR pos, i, j: INTEGER; b: ARRAY IndexEntry OF BYTE; good: BOOLEAN;
  BEGIN
    IF t.indexCount >= (7FFFFFFFH-IndexHeader) DIV IndexEntry THEN res := Overflow
    ELSE pos := LowerBound(t, key, number); i := t.indexCount;
      WHILE (i > pos) & (res = OK) DO
        IF IndexRead(t, i-1, b) THEN good := WriteAt(t.idx, IndexHeader+i*IndexEntry, b, IndexEntry) END;
        DEC(i)
      END;
      IF res = OK THEN
        FOR j := 0 TO IndexEntry-1 DO b[j] := 0 END;
        j := 0; WHILE key[j] # 0X DO b[j] := ORD(key[j]); INC(j) END;
        PutLE(b, 104, 4, number);
        IF WriteAt(t.idx, IndexHeader+pos*IndexEntry, b, IndexEntry) THEN INC(t.indexCount) END
      END
    END
    RETURN res = OK
  END IndexInsert;

  PROCEDURE IndexRemove(VAR t: Table; number: INTEGER): BOOLEAN;
    VAR i, pos: INTEGER; b: ARRAY IndexEntry OF BYTE; good: BOOLEAN;
  BEGIN i := 0; pos := -1;
    WHILE (i < t.indexCount) & (pos < 0) & (res = OK) DO
      IF IndexRead(t, i, b) THEN IF GetLE(b, 104, 4) = number THEN pos := i END END;
      INC(i)
    END;
    IF pos >= 0 THEN
      i := pos+1;
      WHILE (i < t.indexCount) & (res = OK) DO
        IF IndexRead(t, i, b) THEN good := WriteAt(t.idx, IndexHeader+(i-1)*IndexEntry, b, IndexEntry) END;
        INC(i)
      END;
      IF res = OK THEN DEC(t.indexCount) END
    END
    RETURN res = OK
  END IndexRemove;

  PROCEDURE InvalidateIndex(VAR t: Table): BOOLEAN;
    VAR f: F.File; b: ARRAY 1 OF BYTE; good, touched: BOOLEAN;
  BEGIN touched := FALSE;
    IF t.idx # NIL THEN
      t.indexValid := FALSE; t.indexPos := -1; touched := TRUE;
      good := IndexHeaderWrite(t, FALSE)
    ELSE
      (*A detached sidecar must never silently survive DBF modifications.*)
      f := F.Open(t.indexName);
      IF f # NIL THEN
        touched := TRUE; b[0] := 1; good := WriteAt(f, 4, b, 1); F.Close(f);
        IF Drive.res # Drive.OK THEN res := IOError END
      ELSIF Drive.res # Drive.NotFound THEN res := IOError END
    END;
    IF (res = OK) & touched THEN IF ~Drive.Sync() THEN res := IOError END END
    RETURN res = OK
  END InvalidateIndex;

  PROCEDURE FinishIndex(VAR t: Table): BOOLEAN;
    VAR good: BOOLEAN;
  BEGIN
    (*Persist DBF and index contents before publishing the clean header.*)
    IF ~Drive.Sync() THEN res := IOError
    ELSIF IndexHeaderWrite(t, TRUE) THEN
      IF ~Drive.Sync() THEN res := IOError ELSE t.indexValid := TRUE END
    END
    RETURN res = OK
  END FinishIndex;

  PROCEDURE WriteRecord*(VAR t: Table): BOOLEAN;
    VAR endpos: INTEGER; b: ARRAY 1 OF BYTE; good: BOOLEAN; key: Key;
  BEGIN IF Ready(t) THEN
      IF ~t.loaded THEN res := NoRecord
      ELSIF t.recordCount >= (7FFFFFFFH - t.headerSize - 1) DIV t.recordSize THEN res := Overflow
      ELSIF (t.idx # NIL) & ~t.indexValid THEN res := StaleIndex
      ELSE
        good := TRUE;
        IF (t.idx # NIL) & ~t.deleted THEN good := MakeKey(t, key) END;
        IF good THEN good := InvalidateIndex(t) END;
        IF good THEN
        t.data[0] := 20H; IF t.deleted THEN t.data[0] := 2AH END;
        IF WriteAt(t.dbf, t.headerSize+t.recordNo*t.recordSize, t.data, t.recordSize) THEN
          IF t.recordNo = t.recordCount THEN
            endpos := t.headerSize+(t.recordCount+1)*t.recordSize; b[0] := 1AH;
            IF WriteAt(t.dbf, endpos, b, 1) THEN INC(t.recordCount) END
          END;
          IF res = OK THEN good := Header(t) END
        END;
        IF (res = OK) & (t.idx # NIL) THEN
          good := IndexRemove(t, t.recordNo);
          IF good & ~t.deleted THEN good := IndexInsert(t, key, t.recordNo) END;
          IF good THEN good := FinishIndex(t) END
        END
        END
      END
    END
    RETURN res = OK
  END WriteRecord;

  PROCEDURE CloseIndex*(VAR t: Table): BOOLEAN;
  BEGIN res := OK;
    IF t.idx # NIL THEN
      F.Close(t.idx); IF Drive.res # Drive.OK THEN res := IOError END
    END;
    IF t.idx = NIL THEN t.keyProc := NIL; t.indexValid := FALSE; t.indexPos := -1 END
    RETURN res = OK
  END CloseIndex;

  PROCEDURE BuildIndex(VAR t: Table; callback: KeyProc; replace: BOOLEAN): BOOLEAN;
    VAR saved: ARRAY MaxRecord OF BYTE; i, number, code: INTEGER;
      loaded, deleted, good: BOOLEAN; key: Key; f: F.File;
  BEGIN IF Ready(t) THEN
      IF (callback = NIL) OR ((t.idx # NIL) & ~replace) THEN res := BadArgument
      ELSE
        good := CloseIndex(t);
        IF good THEN
          f := F.Open(t.indexName);
          IF f # NIL THEN
            F.Close(f);
            IF Drive.res # Drive.OK THEN res := IOError
            ELSIF ~replace THEN res := BadArgument
            ELSIF ~F.Delete(t.indexName) THEN res := IOError END
          ELSIF Drive.res # Drive.NotFound THEN res := IOError END;
          IF res = OK THEN
            t.idx := F.Create(t.indexName);
            IF t.idx = NIL THEN res := IOError
            ELSE
              number := t.recordNo; loaded := t.loaded; deleted := t.deleted;
              IF loaded THEN FOR i := 0 TO t.recordSize-1 DO saved[i] := t.data[i] END END;
              t.indexCount := 0; t.indexPos := -1; t.keyProc := callback;
              good := IndexHeaderWrite(t, FALSE);
              IF good THEN IF ~Drive.Sync() THEN res := IOError END END;
              i := 0;
              WHILE (i < t.recordCount) & (res = OK) DO
                IF ReadRecord(t, i) THEN
                  IF ~t.deleted THEN
                    IF MakeKey(t, key) THEN good := IndexInsert(t, key, i) END
                  END
                END; INC(i)
              END;
              IF res = OK THEN good := FinishIndex(t) END;
              code := res;
              IF loaded THEN FOR i := 0 TO t.recordSize-1 DO t.data[i] := saved[i] END END;
              t.recordNo := number; t.loaded := loaded; t.deleted := deleted;
              res := code
            END
          END
        END
      END
    END
    RETURN res = OK
  END BuildIndex;

  PROCEDURE CreateIndex*(VAR t: Table; callback: KeyProc): BOOLEAN;
  RETURN BuildIndex(t, callback, FALSE)
  END CreateIndex;

  PROCEDURE RebuildIndex*(VAR t: Table; callback: KeyProc): BOOLEAN;
  RETURN BuildIndex(t, callback, TRUE)
  END RebuildIndex;

  PROCEDURE OpenIndex*(VAR t: Table; callback: KeyProc): BOOLEAN;
    VAR h: ARRAY IndexHeader OF BYTE; b: ARRAY IndexEntry OF BYTE;
      previous: Key; i, j, number, last, order, code: INTEGER; good: BOOLEAN;
  BEGIN IF Ready(t) THEN
      IF (t.idx # NIL) OR (callback = NIL) THEN res := BadArgument
      ELSE t.idx := F.Open(t.indexName);
        IF t.idx = NIL THEN
          IF Drive.res = Drive.NotFound THEN res := NoIndex ELSE res := IOError END
        ELSIF t.idx.size < IndexHeader THEN res := Corrupt
        ELSIF ReadAt(t.idx, 0, h, IndexHeader) THEN
          IF (h[0] # ORD("I")) OR (h[1] # ORD("D")) OR
            (h[2] # ORD("X")) OR (h[3] # ORD("1")) THEN res := Unsupported
          ELSIF h[4] # 0 THEN res := StaleIndex
          ELSIF (h[11] >= 128) OR (h[15] >= 128) THEN res := Corrupt
          ELSE
            t.indexCount := GetLE(h, 8, 4);
            IF (GetLE(h, 12, 4) # t.recordCount) OR
              (GetLE(h, 16, 4) # t.recordSize) OR
              (GetLE(h, 20, 4) # t.headerSize) THEN res := StaleIndex
            ELSIF (t.indexCount > t.recordCount) OR
              (t.indexCount > (t.idx.size-IndexHeader) DIV IndexEntry) THEN res := Corrupt
            ELSE
              i := 0; last := -1; previous := "";
              WHILE (i < t.indexCount) & (res = OK) DO
                IF IndexRead(t, i, b) THEN
                  number := GetLE(b, 104, 4); order := Compare(previous, b);
                  IF (i > 0) & ((order > 0) OR ((order = 0) & (last >= number))) THEN res := Corrupt
                  ELSE
                    FOR j := 0 TO MaxKey DO previous[j] := CHR(b[j]) END; last := number
                  END
                END; INC(i)
              END
            END
          END
        END;
        IF res = OK THEN t.keyProc := callback; t.indexValid := TRUE; t.indexPos := -1
        ELSE code := res; good := CloseIndex(t); res := code END
      END
    END
    RETURN res = OK
  END OpenIndex;

  PROCEDURE DropIndex*(VAR t: Table): BOOLEAN;
    VAR good: BOOLEAN;
  BEGIN IF Ready(t) THEN
      IF CloseIndex(t) THEN
        good := F.Delete(t.indexName);
        IF ~good THEN IF Drive.res = Drive.NotFound THEN res := NoIndex ELSE res := IOError END END
      END
    END
    RETURN res = OK
  END DropIndex;

  PROCEDURE IndexReady(VAR t: Table): BOOLEAN;
  BEGIN IF Ready(t) THEN
      IF t.idx = NIL THEN res := NoIndex ELSIF ~t.indexValid THEN res := StaleIndex END
    END
    RETURN res = OK
  END IndexReady;

  PROCEDURE ReadIndex*(VAR t: Table; position: INTEGER): BOOLEAN;
    VAR b: ARRAY IndexEntry OF BYTE; good: BOOLEAN;
  BEGIN IF IndexReady(t) THEN
      IF (position < 0) OR (position >= t.indexCount) THEN res := NotFound
      ELSIF IndexRead(t, position, b) THEN
        good := ReadRecord(t, GetLE(b, 104, 4));
        IF good THEN
          IF t.deleted THEN res := StaleIndex; t.indexValid := FALSE
          ELSE t.indexPos := position END
        END
      END
    END
    RETURN res = OK
  END ReadIndex;

  PROCEDURE First*(VAR t: Table): BOOLEAN;
  RETURN ReadIndex(t, 0)
  END First;

  PROCEDURE Last*(VAR t: Table): BOOLEAN;
  RETURN ReadIndex(t, t.indexCount-1)
  END Last;

  PROCEDURE Next*(VAR t: Table): BOOLEAN;
  RETURN ReadIndex(t, t.indexPos+1)
  END Next;

  PROCEDURE Previous*(VAR t: Table): BOOLEAN;
  RETURN ReadIndex(t, t.indexPos-1)
  END Previous;

  PROCEDURE SeekKey*(VAR t: Table; key: ARRAY OF CHAR): BOOLEAN;
    VAR n, pos: INTEGER; b: ARRAY IndexEntry OF BYTE; good: BOOLEAN;
  BEGIN IF IndexReady(t) THEN
      n := 0; WHILE (n < LEN(key)) & (key[n] # 0X) DO INC(n) END;
      IF (n > MaxKey) OR (n = LEN(key)) THEN res := BadArgument
      ELSE pos := LowerBound(t, key, -1);
        IF res = OK THEN
          IF pos = t.indexCount THEN res := NotFound
          ELSIF IndexRead(t, pos, b) THEN
            IF Compare(key, b) # 0 THEN res := NotFound ELSE good := ReadIndex(t, pos) END
          END
        END
      END
    END
    RETURN res = OK
  END SeekKey;

  PROCEDURE Sync*(VAR t: Table): BOOLEAN;
  BEGIN IF Ready(t) THEN IF ~Drive.Sync() THEN res := IOError END END
    RETURN res = OK
  END Sync;

  PROCEDURE ClearField*(VAR t: Table; index: INTEGER): BOOLEAN;
    VAR i: INTEGER;
  BEGIN IF Ready(t) THEN
      IF ~t.loaded THEN res := NoRecord
      ELSIF (index < 0) OR (index >= t.fieldCount) THEN res := BadArgument
      ELSE FOR i := t.offsets[index] TO t.offsets[index]+t.fields[index].length-1 DO t.data[i] := 20H END
      END
    END
    RETURN res = OK
  END ClearField;

  PROCEDURE Bounds(VAR t: Table; index: INTEGER; VAR lo, hi: INTEGER);
  BEGIN lo := t.offsets[index]; hi := lo+t.fields[index].length;
    WHILE (lo < hi) & (t.data[lo] = 20H) DO INC(lo) END;
    WHILE (hi > lo) & (t.data[hi-1] = 20H) DO DEC(hi) END
  END Bounds;

  PROCEDURE ReadString*(VAR t: Table; index: INTEGER; VAR text: ARRAY OF CHAR): BOOLEAN;
    VAR lo, hi, i: INTEGER;
  BEGIN IF Check(t, index, "C") THEN
      lo := t.offsets[index]; hi := lo+t.fields[index].length;
      WHILE (hi > lo) & (t.data[hi-1] = 20H) DO DEC(hi) END;
      IF LEN(text) <= hi-lo THEN res := BufferSmall
      ELSE FOR i := lo TO hi-1 DO text[i-lo] := CHR(t.data[i]) END; text[hi-lo] := 0X END
    END
    RETURN res = OK
  END ReadString;

  PROCEDURE TextLength(text: ARRAY OF CHAR): INTEGER;
    VAR n: INTEGER;
  BEGIN n := 0; WHILE (n < LEN(text)) & (text[n] # 0X) DO INC(n) END
    RETURN n
  END TextLength;

  PROCEDURE WriteString*(VAR t: Table; index: INTEGER; text: ARRAY OF CHAR): BOOLEAN;
    VAR n, i, off: INTEGER; good: BOOLEAN;
  BEGIN IF Check(t, index, "C") THEN
      n := TextLength(text);
      IF n > t.fields[index].length THEN res := Overflow
      ELSE good := ClearField(t, index); off := t.offsets[index];
        FOR i := 0 TO n-1 DO t.data[off+i] := ORD(text[i]) END
      END
    END
    RETURN res = OK
  END WriteString;

  PROCEDURE ReadBoolean*(VAR t: Table; index: INTEGER; VAR value: BOOLEAN): BOOLEAN;
    VAR ch: CHAR;
  BEGIN IF Check(t, index, "L") THEN
      ch := Upper(CHR(t.data[t.offsets[index]]));
      IF (ch = "T") OR (ch = "Y") THEN value := TRUE
      ELSIF (ch = "F") OR (ch = "N") THEN value := FALSE
      ELSIF (ch = "?") OR (ch = " ") THEN res := Empty ELSE res := Corrupt END
    END
    RETURN res = OK
  END ReadBoolean;

  PROCEDURE WriteBoolean*(VAR t: Table; index: INTEGER; value: BOOLEAN): BOOLEAN;
  BEGIN IF Check(t, index, "L") THEN
      IF value THEN t.data[t.offsets[index]] := ORD("T") ELSE t.data[t.offsets[index]] := ORD("F") END
    END
    RETURN res = OK
  END WriteBoolean;

  PROCEDURE ReadDate*(VAR t: Table; index: INTEGER; VAR date: DateTime.Date): BOOLEAN;
    VAR text: ARRAY 9 OF CHAR; i, lo, hi: INTEGER;
  BEGIN IF Check(t, index, "D") THEN
      Bounds(t, index, lo, hi);
      IF lo = hi THEN res := Empty
      ELSE FOR i := 0 TO 7 DO text[i] := CHR(t.data[t.offsets[index]+i]) END;
        text[8] := 0X; IF ~DateTime.ParseDate(text, date) THEN res := Corrupt END
      END
    END
    RETURN res = OK
  END ReadDate;

  PROCEDURE WriteDate*(VAR t: Table; index: INTEGER; date: DateTime.Date): BOOLEAN;
    VAR text: ARRAY 9 OF CHAR; i: INTEGER;
  BEGIN IF Check(t, index, "D") THEN
      IF ~DateTime.FormatDate(date, text) THEN res := BadArgument
      ELSE FOR i := 0 TO 7 DO t.data[t.offsets[index]+i] := ORD(text[i]) END END
    END
    RETURN res = OK
  END WriteDate;

  PROCEDURE ParseInt(VAR t: Table; lo, hi: INTEGER; VAR value: INTEGER): BOOLEAN;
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
      IF res = OK THEN IF negative THEN value := n ELSE value := -n END END
    END
    RETURN res = OK
  END ParseInt;

  PROCEDURE ReadInteger*(VAR t: Table; index: INTEGER; VAR value: INTEGER): BOOLEAN;
    VAR lo, hi: INTEGER; good: BOOLEAN;
  BEGIN IF Check(t, index, "N") THEN
      IF t.fields[index].precision # 0 THEN res := WrongType
      ELSE Bounds(t, index, lo, hi); good := ParseInt(t, lo, hi, value) END
    END
    RETURN res = OK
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

  PROCEDURE PutText(VAR t: Table; index: INTEGER; text: ARRAY OF CHAR; n: INTEGER): BOOLEAN;
    VAR i, off: INTEGER; good: BOOLEAN;
  BEGIN IF n > t.fields[index].length THEN res := Overflow
    ELSE good := ClearField(t, index); off := t.offsets[index]+t.fields[index].length-n;
      FOR i := 0 TO n-1 DO t.data[off+i] := ORD(text[i]) END
    END
    RETURN res = OK
  END PutText;

  PROCEDURE WriteInteger*(VAR t: Table; index, value: INTEGER): BOOLEAN;
    VAR text: ARRAY 12 OF CHAR; n: INTEGER; good: BOOLEAN;
  BEGIN IF Check(t, index, "N") THEN
      IF t.fields[index].precision # 0 THEN res := WrongType
      ELSE IntText(value, text, n); good := PutText(t, index, text, n) END
    END
    RETURN res = OK
  END WriteInteger;

  PROCEDURE ReadReal*(VAR t: Table; index: INTEGER; VAR value: REAL): BOOLEAN;
    VAR lo, hi, digits, fractions, digit: INTEGER; n, scale: REAL; negative, point: BOOLEAN;
  BEGIN IF Check(t, index, "N") THEN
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
    RETURN res = OK
  END ReadReal;

  PROCEDURE WriteReal*(VAR t: Table; index: INTEGER; value: REAL): BOOLEAN;
    (*Decimal digit extraction avoids scaling into a 32-bit INTEGER.*)
    VAR text: ARRAY 24 OF CHAR; n, i, k, digit, whole: INTEGER;
      x, scale, round: REAL; negative, good: BOOLEAN;
  BEGIN IF Check(t, index, "N") THEN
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
          good := PutText(t, index, text, n)
        END
      END
    END
    RETURN res = OK
  END WriteReal;

  PROCEDURE ReadMemo*(VAR t: Table; index: INTEGER; VAR text: ARRAY OF CHAR): BOOLEAN;
    VAR lo, hi, block, n: INTEGER; ch, previous: BYTE; good, done: BOOLEAN;
  BEGIN IF Check(t, index, "M") THEN
      Bounds(t, index, lo, hi);
      IF LEN(text) = 0 THEN res := BufferSmall
      ELSIF lo = hi THEN text[0] := 0X
      ELSIF ParseInt(t, lo, hi, block) THEN
        IF block = 0 THEN text[0] := 0X
        ELSIF (block < 1) OR (block >= t.nextBlock) THEN res := Corrupt
        ELSIF F.Seek(t.dbt, block*512) THEN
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
    RETURN res = OK
  END ReadMemo;

  PROCEDURE WriteMemo*(VAR t: Table; index: INTEGER; text: ARRAY OF CHAR): BOOLEAN;
    VAR b: ARRAY 512 OF BYTE; ptr: ARRAY 12 OF CHAR;
      n, blocks, start, i, j, count, length, next: INTEGER; good: BOOLEAN;
  BEGIN IF Check(t, index, "M") THEN
      n := TextLength(text); i := 0;
      IF (n > 0) & (text[n-1] = 1AX) THEN res := BadArgument END;
      WHILE (i+1 < n) & (res = OK) DO
        IF (text[i] = 1AX) & (text[i+1] = 1AX) THEN res := BadArgument END; INC(i)
      END;
      IF res = OK THEN
        IF n = 0 THEN good := ClearField(t, index)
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
              good := WriteAt(t.dbt, (start+i)*512, b, 512); INC(i)
            END;
            IF res = OK THEN
              PutLE(b, 0, 4, next); good := WriteAt(t.dbt, 0, b, 4);
              IF good THEN t.nextBlock := next;
                IntText(start, ptr, length); good := PutText(t, index, ptr, length)
              END
            END
          END
        END
      END
    END
    RETURN res = OK
  END WriteMemo;
BEGIN res := OK
END DBF.
