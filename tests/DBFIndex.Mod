MODULE DBFIndex;
  IMPORT F := FlatDir, Drive := FlatDrive, T := DBFTypes, DBF, SYSTEM;
  CONST
    IndexHeader = 32; IndexEntry = 108;
    MaxRecord = T.MaxRecord; MaxKey* = T.MaxKey;
    OK* = T.OK; IOError* = T.IOError; BadArgument* = T.BadArgument; Closed* = T.Closed;
    Corrupt* = T.Corrupt; Unsupported* = T.Unsupported; WrongType* = T.WrongType; NoRecord* = T.NoRecord;
    Empty* = T.Empty; Overflow* = T.Overflow; BufferSmall* = T.BufferSmall; NotFound* = T.NotFound;
    StaleIndex* = T.StaleIndex; NoIndex* = T.NoIndex;
  TYPE KeyBytes = ARRAY MaxKey+1 OF BYTE;
    Table = T.Table; Key* = T.Key; KeyProc* = T.KeyProc;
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

  PROCEDURE ReadAt(VAR f: F.File; pos: INTEGER; VAR b: ARRAY OF BYTE; n: INTEGER);
    VAR count: INTEGER;
  BEGIN F.Seek(f, pos);
    IF Drive.res # Drive.OK THEN res := IOError
    ELSE count := F.Read(f, b, n); IF count # n THEN res := IOError END
    END
  END ReadAt;

  PROCEDURE WriteAt(VAR f: F.File; pos: INTEGER; b: ARRAY OF BYTE; n: INTEGER);
    VAR count: INTEGER;
  BEGIN F.Seek(f, pos);
    IF Drive.res # Drive.OK THEN res := IOError
    ELSE count := F.Write(f, b, n); IF count # n THEN res := IOError END
    END
  END WriteAt;

  PROCEDURE Ready(VAR t: Table);
  BEGIN res := OK; IF ~t.dbf.open THEN res := Closed END
  END Ready;

  PROCEDURE SetName(VAR t: Table; name: ARRAY OF CHAR);
    VAR i: INTEGER;
  BEGIN t.indexName := name; i := 0;
    WHILE t.indexName[i] # 0X DO INC(i) END;
    t.indexName[i-3] := "I"; t.indexName[i-2] := "D"; t.indexName[i-1] := "X"
  END SetName;

  PROCEDURE ReadRecord(VAR t: Table; number: INTEGER);
  BEGIN DBF.ReadRecord(t, number); res := DBF.res
  END ReadRecord;

  PROCEDURE WriteHeader(VAR t: Table; clean: BOOLEAN);
    VAR b: ARRAY IndexHeader OF BYTE;
  BEGIN DBF.Fill(b, 0);
    b[0] := ORD("I"); b[1] := ORD("D"); b[2] := ORD("X"); b[3] := ORD("1");
    IF ~clean THEN b[4] := 1 END;
    PutLE(b, 8, 4, t.indexCount); PutLE(b, 12, 4, t.recordCount);
    PutLE(b, 16, 4, t.recordSize); PutLE(b, 20, 4, t.headerSize);
    WriteAt(t.idx, 0, b, IndexHeader)
  END WriteHeader;

  PROCEDURE ReadEntry(VAR t: Table; pos: INTEGER; VAR b: ARRAY OF BYTE);
    VAR i: INTEGER;
  BEGIN
    ReadAt(t.idx, IndexHeader+pos*IndexEntry, b, IndexEntry);
    IF res = OK THEN
      i := 0; WHILE (i <= MaxKey) & (b[i] # 0) DO INC(i) END;
      IF (i > MaxKey) OR (b[107] >= 128) THEN res := Corrupt
      ELSIF GetLE(b, 104, 4) >= t.recordCount THEN res := Corrupt END
    END
  END ReadEntry;

  PROCEDURE Compare(key: ARRAY OF CHAR; b: ARRAY OF BYTE): INTEGER;
    VAR i, order: INTEGER;
  BEGIN i := 0;
    WHILE (i < MaxKey) & (key[i] # 0X) & (ORD(key[i]) = b[i]) DO INC(i) END;
    order := ORD(key[i])-b[i]
    RETURN order
  END Compare;

  PROCEDURE MakeKey(VAR t: Table; VAR key: Key);
    VAR i: INTEGER;
  BEGIN DBF.Fill(SYSTEM.VAL(KeyBytes, key), 0FFH);
    DBF.SetResult(OK); t.keyProc(t, key); res := DBF.res;
    IF res = OK THEN
      i := 0; WHILE (i <= MaxKey) & (key[i] # 0X) DO INC(i) END;
      IF i > MaxKey THEN res := Overflow END
    END
  END MakeKey;

  PROCEDURE LowerBound(VAR t: Table; key: ARRAY OF CHAR; number: INTEGER): INTEGER;
    VAR lo, hi, mid, order: INTEGER; b: ARRAY IndexEntry OF BYTE;
  BEGIN lo := 0; hi := t.indexCount;
    WHILE (lo < hi) & (res = OK) DO
      mid := lo+(hi-lo) DIV 2;
      ReadEntry(t, mid, b);
      IF res = OK THEN
        order := Compare(key, b);
        IF (order > 0) OR ((order = 0) & (number > GetLE(b, 104, 4))) THEN lo := mid+1
        ELSE hi := mid END
      END
    END
    RETURN lo
  END LowerBound;

  PROCEDURE InsertEntry(VAR t: Table; key: Key; number: INTEGER);
    VAR pos, i, j: INTEGER; b: ARRAY IndexEntry OF BYTE;
  BEGIN
    IF t.indexCount >= (7FFFFFFFH-IndexHeader) DIV IndexEntry THEN res := Overflow
    ELSE pos := LowerBound(t, key, number); i := t.indexCount;
      WHILE (i > pos) & (res = OK) DO
        ReadEntry(t, i-1, b);
        IF res = OK THEN WriteAt(t.idx, IndexHeader+i*IndexEntry, b, IndexEntry) END;
        DEC(i)
      END;
      IF res = OK THEN
        DBF.Fill(b, 0);
        j := 0; WHILE key[j] # 0X DO b[j] := ORD(key[j]); INC(j) END;
        PutLE(b, 104, 4, number);
        WriteAt(t.idx, IndexHeader+pos*IndexEntry, b, IndexEntry);
        IF res = OK THEN INC(t.indexCount) END
      END
    END
  END InsertEntry;

  PROCEDURE RemoveEntry(VAR t: Table; number: INTEGER);
    VAR i, pos: INTEGER; b: ARRAY IndexEntry OF BYTE;
  BEGIN i := 0; pos := -1;
    WHILE (i < t.indexCount) & (pos < 0) & (res = OK) DO
      ReadEntry(t, i, b);
      IF res = OK THEN IF GetLE(b, 104, 4) = number THEN pos := i END
      END;
      INC(i)
    END;
    IF pos >= 0 THEN
      i := pos+1;
      WHILE (i < t.indexCount) & (res = OK) DO
        ReadEntry(t, i, b);
        IF res = OK THEN WriteAt(t.idx, IndexHeader+(i-1)*IndexEntry, b, IndexEntry) END;
        INC(i)
      END;
      IF res = OK THEN DEC(t.indexCount) END
    END
  END RemoveEntry;

  PROCEDURE Invalidate(VAR t: Table);
  BEGIN t.indexValid := FALSE; t.indexPos := -1;
    WriteHeader(t, FALSE);
    IF res = OK THEN Drive.Sync(); IF Drive.res # Drive.OK THEN res := IOError END
    END
  END Invalidate;

  PROCEDURE Finish(VAR t: Table);
  BEGIN
    (*Persist DBF and index contents before publishing the clean header.*)
    Drive.Sync(); IF Drive.res # Drive.OK THEN res := IOError
    ELSE
      WriteHeader(t, TRUE);
      IF res = OK THEN
        Drive.Sync(); IF Drive.res # Drive.OK THEN res := IOError ELSE t.indexValid := TRUE END
      END
    END
  END Finish;

  PROCEDURE Selected(VAR t: Table);
  BEGIN t.indexPos := -1 END Selected;

  PROCEDURE BeforeWrite(VAR t: Table): INTEGER;
  BEGIN res := OK;
    IF ~t.indexValid THEN res := StaleIndex
    ELSE
      IF ~t.deleted THEN MakeKey(t, t.indexKey) END;
      IF res = OK THEN Invalidate(t) END
    END
    RETURN res
  END BeforeWrite;

  PROCEDURE AfterWrite(VAR t: Table): INTEGER;
  BEGIN res := OK;
    RemoveEntry(t, t.recordNo);
    IF (res = OK) & ~t.deleted THEN InsertEntry(t, t.indexKey, t.recordNo) END;
    IF res = OK THEN Finish(t) END
    RETURN res
  END AfterWrite;

  PROCEDURE Close*(VAR t: Table);
  BEGIN res := OK;
    IF t.beforeWrite = BeforeWrite THEN
      IF t.idx.open THEN
        F.Close(t.idx); IF Drive.res # Drive.OK THEN res := IOError END
      END;
      IF ~t.idx.open THEN
        DBF.DetachHooks(t); t.keyProc := NIL; t.indexValid := FALSE; t.indexPos := -1
      END
    END
  END Close;

  PROCEDURE Closing(VAR t: Table): INTEGER;
  BEGIN Close(t)
    RETURN res
  END Closing;

  PROCEDURE Attach(VAR t: Table);
  BEGIN
    DBF.AttachHooks(t, BeforeWrite, AfterWrite, Closing, Selected);
    IF DBF.res # DBF.OK THEN res := DBF.res END
  END Attach;

  PROCEDURE Build(VAR t: Table; callback: KeyProc; replace: BOOLEAN);
    VAR saved: ARRAY MaxRecord OF BYTE; i, number, code: INTEGER; loaded, deleted: BOOLEAN; key: Key; f: F.File;
  BEGIN Ready(t);
    IF res = OK THEN
      IF (callback = NIL) OR
        (((t.beforeWrite # NIL) OR (t.afterWrite # NIL) OR
        (t.onClose # NIL) OR (t.onSelect # NIL)) &
        ((t.beforeWrite # BeforeWrite) OR ~replace)) THEN res := BadArgument
      ELSE
        Close(t);
        IF res = OK THEN
          Init(t); SetName(t, t.dbf.name);
          F.Open(f, t.indexName);
          IF f.open THEN
            F.Close(f);
            IF Drive.res # Drive.OK THEN res := IOError
            ELSIF ~replace THEN res := BadArgument
            ELSE F.Delete(t.indexName); IF Drive.res # Drive.OK THEN res := IOError END
            END
          ELSIF Drive.res # Drive.NotFound THEN res := IOError END;
          IF res = OK THEN
            F.Create(t.idx, t.indexName);
            IF ~t.idx.open THEN res := IOError
            ELSE
              number := t.recordNo; loaded := t.loaded; deleted := t.deleted;
              IF loaded THEN saved := t.data END;
              t.indexCount := 0; t.indexPos := -1; t.keyProc := callback;
              Attach(t);
              IF res = OK THEN WriteHeader(t, FALSE) END;
              IF res = OK THEN Drive.Sync(); IF Drive.res # Drive.OK THEN res := IOError END
              END;
              i := 0;
              WHILE (i < t.recordCount) & (res = OK) DO
                ReadRecord(t, i);
                IF res = OK THEN
                  IF ~t.deleted THEN
                    MakeKey(t, key);
                    IF res = OK THEN InsertEntry(t, key, i) END
                  END
                END; INC(i)
              END;
              IF res = OK THEN Finish(t) END;
              code := res;
              IF loaded THEN t.data := saved END;
              t.recordNo := number; t.loaded := loaded; t.deleted := deleted;
              res := code
            END
          END
        END
      END
    END
  END Build;

  PROCEDURE Create*(VAR t: Table; callback: KeyProc);
  BEGIN Build(t, callback, FALSE)
  END Create;

  PROCEDURE Rebuild*(VAR t: Table; callback: KeyProc);
  BEGIN Build(t, callback, TRUE)
  END Rebuild;

  PROCEDURE ValidateRecords(VAR t: Table);
    VAR saved: ARRAY MaxRecord OF BYTE; key: Key;
      number, i, count, pos, code: INTEGER; loaded, deleted: BOOLEAN;
      b: ARRAY IndexEntry OF BYTE;
  BEGIN number := t.recordNo; loaded := t.loaded; deleted := t.deleted;
    IF loaded THEN saved := t.data END;
    i := 0; count := 0;
    WHILE (i < t.recordCount) & (res = OK) DO
      ReadRecord(t, i);
      IF res = OK THEN
        IF ~t.deleted THEN
          INC(count);
          MakeKey(t, key);
          IF res = OK THEN
            pos := LowerBound(t, key, i);
            IF res = OK THEN
              IF pos = t.indexCount THEN res := StaleIndex
              ELSE
                ReadEntry(t, pos, b);
                IF res = OK THEN
                  IF (Compare(key, b) # 0) OR (GetLE(b, 104, 4) # i) THEN res := StaleIndex END
                END
              END
            END
          END
        END
      END;
      INC(i)
    END;
    IF (res = OK) & (count # t.indexCount) THEN res := StaleIndex END;
    code := res;
    IF loaded THEN t.data := saved END;
    t.recordNo := number; t.loaded := loaded; t.deleted := deleted;
    res := code
  END ValidateRecords;

  PROCEDURE Open*(VAR t: Table; callback: KeyProc);
    VAR h: ARRAY IndexHeader OF BYTE; b: ARRAY IndexEntry OF BYTE; previous: Key; i, j, number, last, order, code: INTEGER;
  BEGIN Ready(t);
    IF res = OK THEN
      IF (t.beforeWrite # NIL) OR (t.afterWrite # NIL) OR (t.onClose # NIL) OR
        (t.onSelect # NIL) OR (callback = NIL) THEN res := BadArgument
      ELSE Init(t); SetName(t, t.dbf.name); F.Open(t.idx, t.indexName);
        IF ~t.idx.open THEN
          IF Drive.res = Drive.NotFound THEN res := NoIndex ELSE res := IOError END
        ELSIF t.idx.size < IndexHeader THEN res := Corrupt
        ELSE
          ReadAt(t.idx, 0, h, IndexHeader);
          IF res = OK THEN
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
                  ReadEntry(t, i, b);
                  IF res = OK THEN
                    number := GetLE(b, 104, 4); order := Compare(previous, b);
                    IF (i > 0) & ((order > 0) OR ((order = 0) & (last >= number))) THEN res := Corrupt
                    ELSE
                      FOR j := 0 TO MaxKey DO previous[j] := CHR(b[j]) END; last := number
                    END
                  END; INC(i)
                END
              END
            END
          END
        END;
        IF res = OK THEN
          t.keyProc := callback; ValidateRecords(t);
          IF res = OK THEN Attach(t) END
        END;
        IF res = OK THEN t.indexValid := TRUE; t.indexPos := -1
        ELSE
          code := res;
          IF t.idx.open THEN F.Close(t.idx) END;
          t.keyProc := NIL; res := code
        END
      END
    END
  END Open;

  PROCEDURE Drop*(VAR t: Table);
  BEGIN Ready(t);
    IF res = OK THEN
      Close(t);
      IF res = OK THEN
        SetName(t, t.dbf.name); F.Delete(t.indexName);
        IF Drive.res # Drive.OK THEN IF Drive.res = Drive.NotFound THEN res := NoIndex ELSE res := IOError END
        END
      END
    END
  END Drop;

  PROCEDURE CheckAttached(VAR t: Table);
  BEGIN Ready(t);
    IF res = OK THEN
      IF t.beforeWrite # BeforeWrite THEN res := NoIndex ELSIF ~t.indexValid THEN res := StaleIndex END
    END
  END CheckAttached;

  PROCEDURE Read*(VAR t: Table; position: INTEGER);
    VAR b: ARRAY IndexEntry OF BYTE;
  BEGIN CheckAttached(t);
    IF res = OK THEN
      IF (position < 0) OR (position >= t.indexCount) THEN res := NotFound
      ELSE
        ReadEntry(t, position, b);
        IF res = OK THEN
          ReadRecord(t, GetLE(b, 104, 4));
          IF res = OK THEN
            IF t.deleted THEN res := StaleIndex; t.indexValid := FALSE
            ELSE t.indexPos := position END
          END
        END
      END
    END
  END Read;

  PROCEDURE First*(VAR t: Table);
  BEGIN Read(t, 0)
  END First;

  PROCEDURE Last*(VAR t: Table);
  BEGIN CheckAttached(t);
    IF res = OK THEN Read(t, t.indexCount-1) END
  END Last;

  PROCEDURE Next*(VAR t: Table);
  BEGIN CheckAttached(t);
    IF res = OK THEN Read(t, t.indexPos+1) END
  END Next;

  PROCEDURE Previous*(VAR t: Table);
  BEGIN CheckAttached(t);
    IF res = OK THEN Read(t, t.indexPos-1) END
  END Previous;

  PROCEDURE SeekKey*(VAR t: Table; key: ARRAY OF CHAR);
    VAR n, pos: INTEGER; b: ARRAY IndexEntry OF BYTE;
  BEGIN CheckAttached(t);
    IF res = OK THEN
      n := 0; WHILE key[n] # 0X DO INC(n) END;
      IF n > MaxKey THEN res := BadArgument
      ELSE pos := LowerBound(t, key, -1);
        IF res = OK THEN
          IF pos = t.indexCount THEN res := NotFound
          ELSE
            ReadEntry(t, pos, b);
            IF res = OK THEN
              IF Compare(key, b) # 0 THEN res := NotFound ELSE Read(t, pos) END
            END
          END
        END
      END
    END
  END SeekKey;

BEGIN
  ASSERT(SYSTEM.SIZE(KeyBytes) = SYSTEM.SIZE(Key));
  res := OK
END DBFIndex.
