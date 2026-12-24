MODULE DBFIndex;
  IMPORT F := FlatDir, Drive := FlatDrive, T := DBFTypes, DBF;
  CONST
    IndexHeader = 32; IndexEntry = 108;
    MaxRecord = T.MaxRecord; MaxKey* = T.MaxKey;
    OK* = T.OK; IOError* = T.IOError; BadArgument* = T.BadArgument; Closed* = T.Closed;
    Corrupt* = T.Corrupt; Unsupported* = T.Unsupported; WrongType* = T.WrongType; NoRecord* = T.NoRecord;
    Empty* = T.Empty; Overflow* = T.Overflow; BufferSmall* = T.BufferSmall; NotFound* = T.NotFound;
    StaleIndex* = T.StaleIndex; NoIndex* = T.NoIndex;
  TYPE Table = T.Table; Key* = T.Key; KeyProc* = T.KeyProc;
  VAR res*: INTEGER;

  PROCEDURE Init(VAR t: Table);
  BEGIN F.Init(t.idx); t.keyProc := NIL; t.indexName := "";
    t.indexCount := 0; t.indexPos := -1; t.indexValid := FALSE
  END Init;

  PROCEDURE GetLE(b: ARRAY OF BYTE; off, count: INTEGER): INTEGER;
    VAR i, n: INTEGER;
  BEGIN n := 0;
    FOR i := count - 1 TO 0 BY -1 DO n := n * 256 + b[off + i] END
    RETURN n
  END GetLE;

  PROCEDURE PutLE(VAR b: ARRAY OF BYTE; off, count, n: INTEGER);
    VAR i: INTEGER;
  BEGIN FOR i := 0 TO count - 1 DO b[off + i] := n; n := ROR(n, 8) END
  END PutLE;

  PROCEDURE ReadAt(VAR f: F.File; pos: INTEGER; VAR b: ARRAY OF BYTE; n: INTEGER): BOOLEAN;
    VAR good: BOOLEAN;
  BEGIN good := FALSE;
    IF F.Seek(f, pos) THEN good := F.Read(f, b, n) = n END;
    IF ~good THEN res := IOError END
    RETURN good
  END ReadAt;

  PROCEDURE WriteAt(VAR f: F.File; pos: INTEGER; b: ARRAY OF BYTE; n: INTEGER): BOOLEAN;
    VAR good: BOOLEAN;
  BEGIN good := FALSE;
    IF F.Seek(f, pos) THEN good := F.Write(f, b, n) = n END;
    IF ~good THEN res := IOError END
    RETURN good
  END WriteAt;

  PROCEDURE Ready(VAR t: Table): BOOLEAN;
  BEGIN res := OK; IF ~t.dbf.open THEN res := Closed END
    RETURN res = OK
  END Ready;

  PROCEDURE SetName(VAR t: Table; name: ARRAY OF CHAR);
    VAR i: INTEGER;
  BEGIN t.indexName := name; i := 0;
    WHILE t.indexName[i] # 0X DO INC(i) END;
    t.indexName[i-3] := "I"; t.indexName[i-2] := "D"; t.indexName[i-1] := "X"
  END SetName;

  PROCEDURE ReadRecord(VAR t: Table; number: INTEGER): BOOLEAN;
  VAR good: BOOLEAN;
  BEGIN good := DBF.ReadRecord(t, number); res := DBF.res
    RETURN res = OK
  END ReadRecord;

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
    DBF.SetResult(OK); t.keyProc(t, key); res := DBF.res;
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
    VAR good: BOOLEAN;
  BEGIN t.indexValid := FALSE; t.indexPos := -1;
    good := IndexHeaderWrite(t, FALSE);
    IF good THEN IF ~Drive.Sync() THEN res := IOError END END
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

  PROCEDURE Selected(VAR t: Table);
  BEGIN t.indexPos := -1 END Selected;

  PROCEDURE BeforeWrite(VAR t: Table): INTEGER;
    VAR good: BOOLEAN;
  BEGIN res := OK;
    IF ~t.indexValid THEN res := StaleIndex
    ELSE good := TRUE;
      IF ~t.deleted THEN good := MakeKey(t, t.indexKey) END;
      IF good THEN good := InvalidateIndex(t) END
    END
    RETURN res
  END BeforeWrite;

  PROCEDURE AfterWrite(VAR t: Table): INTEGER;
    VAR good: BOOLEAN;
  BEGIN res := OK;
    good := IndexRemove(t, t.recordNo);
    IF good & ~t.deleted THEN good := IndexInsert(t, t.indexKey, t.recordNo) END;
    IF good THEN good := FinishIndex(t) END
    RETURN res
  END AfterWrite;

  PROCEDURE CloseIndex*(VAR t: Table): BOOLEAN;
  BEGIN res := OK;
    IF t.beforeWrite = BeforeWrite THEN
      IF t.idx.open THEN
        F.Close(t.idx); IF Drive.res # Drive.OK THEN res := IOError END
      END;
      IF ~t.idx.open THEN
        DBF.DetachHooks(t); t.keyProc := NIL; t.indexValid := FALSE; t.indexPos := -1
      END
    END
    RETURN res = OK
  END CloseIndex;

  PROCEDURE Closing(VAR t: Table): INTEGER;
    VAR good: BOOLEAN;
  BEGIN good := CloseIndex(t)
    RETURN res
  END Closing;

  PROCEDURE Attach(VAR t: Table): BOOLEAN;
  BEGIN
    IF ~DBF.AttachHooks(t, BeforeWrite, AfterWrite, Closing, Selected) THEN res := DBF.res END
    RETURN res = OK
  END Attach;

  PROCEDURE BuildIndex(VAR t: Table; callback: KeyProc; replace: BOOLEAN): BOOLEAN;
    VAR saved: ARRAY MaxRecord OF BYTE; i, number, code: INTEGER;
      loaded, deleted, good: BOOLEAN; key: Key; f: F.File;
  BEGIN F.Init(f); IF Ready(t) THEN
      IF (callback = NIL) OR
        (((t.beforeWrite # NIL) OR (t.afterWrite # NIL) OR
          (t.onClose # NIL) OR (t.onSelect # NIL)) &
          ((t.beforeWrite # BeforeWrite) OR ~replace)) THEN res := BadArgument
      ELSE
        good := CloseIndex(t);
        IF good THEN
          Init(t); SetName(t, t.dbf.name);
          good := F.Open(f, t.indexName);
          IF f.open THEN
            F.Close(f);
            IF Drive.res # Drive.OK THEN res := IOError
            ELSIF ~replace THEN res := BadArgument
            ELSIF ~F.Delete(t.indexName) THEN res := IOError END
          ELSIF Drive.res # Drive.NotFound THEN res := IOError END;
          IF res = OK THEN
            good := F.Create(t.idx, t.indexName);
            IF ~t.idx.open THEN res := IOError
            ELSE
              number := t.recordNo; loaded := t.loaded; deleted := t.deleted;
              IF loaded THEN FOR i := 0 TO t.recordSize-1 DO saved[i] := t.data[i] END END;
              t.indexCount := 0; t.indexPos := -1; t.keyProc := callback;
              good := Attach(t);
              IF good THEN good := IndexHeaderWrite(t, FALSE) END;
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

  PROCEDURE ValidateRecords(VAR t: Table): BOOLEAN;
    VAR saved: ARRAY MaxRecord OF BYTE; key: Key;
      number, i, count, pos, code: INTEGER; loaded, deleted: BOOLEAN;
      b: ARRAY IndexEntry OF BYTE;
  BEGIN number := t.recordNo; loaded := t.loaded; deleted := t.deleted;
    IF loaded THEN FOR i := 0 TO t.recordSize-1 DO saved[i] := t.data[i] END END;
    i := 0; count := 0;
    WHILE (i < t.recordCount) & (res = OK) DO
      IF ReadRecord(t, i) THEN
        IF ~t.deleted THEN
          INC(count);
          IF MakeKey(t, key) THEN
            pos := LowerBound(t, key, i);
            IF res = OK THEN
              IF pos = t.indexCount THEN res := StaleIndex
              ELSIF IndexRead(t, pos, b) THEN
                IF (Compare(key, b) # 0) OR (GetLE(b, 104, 4) # i) THEN res := StaleIndex END
              END
            END
          END
        END
      END;
      INC(i)
    END;
    IF (res = OK) & (count # t.indexCount) THEN res := StaleIndex END;
    code := res;
    IF loaded THEN FOR i := 0 TO t.recordSize-1 DO t.data[i] := saved[i] END END;
    t.recordNo := number; t.loaded := loaded; t.deleted := deleted;
    res := code
    RETURN res = OK
  END ValidateRecords;

  PROCEDURE OpenIndex*(VAR t: Table; callback: KeyProc): BOOLEAN;
    VAR h: ARRAY IndexHeader OF BYTE; b: ARRAY IndexEntry OF BYTE;
      previous: Key; i, j, number, last, order, code: INTEGER; good: BOOLEAN;
  BEGIN IF Ready(t) THEN
      IF (t.beforeWrite # NIL) OR (t.afterWrite # NIL) OR (t.onClose # NIL) OR
        (t.onSelect # NIL) OR (callback = NIL) THEN res := BadArgument
      ELSE Init(t); SetName(t, t.dbf.name); good := F.Open(t.idx, t.indexName);
        IF ~t.idx.open THEN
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
        IF res = OK THEN
          t.keyProc := callback; good := ValidateRecords(t);
          IF good THEN good := Attach(t) END
        END;
        IF res = OK THEN t.indexValid := TRUE; t.indexPos := -1
        ELSE
          code := res;
          IF t.idx.open THEN F.Close(t.idx) END;
          t.keyProc := NIL; res := code
        END
      END
    END
    RETURN res = OK
  END OpenIndex;

  PROCEDURE DropIndex*(VAR t: Table): BOOLEAN;
    VAR good: BOOLEAN;
  BEGIN IF Ready(t) THEN
      IF CloseIndex(t) THEN
        SetName(t, t.dbf.name); good := F.Delete(t.indexName);
        IF ~good THEN IF Drive.res = Drive.NotFound THEN res := NoIndex ELSE res := IOError END END
      END
    END
    RETURN res = OK
  END DropIndex;

  PROCEDURE IndexReady(VAR t: Table): BOOLEAN;
  BEGIN IF Ready(t) THEN
      IF t.beforeWrite # BeforeWrite THEN res := NoIndex ELSIF ~t.indexValid THEN res := StaleIndex END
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
    VAR good: BOOLEAN;
  BEGIN IF IndexReady(t) THEN good := ReadIndex(t, t.indexCount-1) END
    RETURN res = OK
  END Last;

  PROCEDURE Next*(VAR t: Table): BOOLEAN;
    VAR good: BOOLEAN;
  BEGIN IF IndexReady(t) THEN good := ReadIndex(t, t.indexPos+1) END
    RETURN res = OK
  END Next;

  PROCEDURE Previous*(VAR t: Table): BOOLEAN;
    VAR good: BOOLEAN;
  BEGIN IF IndexReady(t) THEN good := ReadIndex(t, t.indexPos-1) END
    RETURN res = OK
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

BEGIN res := OK
END DBFIndex.
