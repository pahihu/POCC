MODULE DBFIndex;
  IMPORT F := FlatDir, Drive := FlatDrive, T := DBFTypes, DBF, SYSTEM;
  CONST
    IndexHeader = 32; IndexEntry = 108;
    RecordFlags = {T.LoadedBit, T.DeletedBit};
    MaxRecord = T.MaxRecord; MaxKey* = T.MaxKey;
    OK* = T.OK; IOError* = T.IOError; BadArgument* = T.BadArgument; Closed* = T.Closed;
    Corrupt* = T.Corrupt; Unsupported* = T.Unsupported; WrongType* = T.WrongType; NoRecord* = T.NoRecord;
    Empty* = T.Empty; Overflow* = T.Overflow; BufferSmall* = T.BufferSmall; NotFound* = T.NotFound;
    StaleIndex* = T.StaleIndex; NoIndex* = T.NoIndex;
  TYPE
    Table = T.Table; Key* = T.Key; KeyProc* = T.KeyProc;
    HeaderBytes = ARRAY IndexHeader OF BYTE;
    EntryBytes = ARRAY IndexEntry OF BYTE;
    (*RISC5 little-endian disk layout; alignment supplies bytes 5..7.*)
    Header = RECORD
      magic: ARRAY 4 OF CHAR;
      dirty: BYTE;
      count, records, recordSize, headerSize: INTEGER;
      reserved: ARRAY 8 OF BYTE
    END;
    (*INTEGER alignment supplies the three reserved bytes after key.*)
    Entry = RECORD
      key: Key;
      number: INTEGER
    END;
    KeyBytes = ARRAY MaxKey+1 OF BYTE;
  VAR res*: INTEGER;

  PROCEDURE Init(VAR t: Table);
  BEGIN F.Init(t.idx); t.keyProc := NIL; t.indexName := "";
    t.indexCount := 0; t.indexPos := -1; EXCL(t.flags, T.IndexValidBit)
  END Init;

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
    VAR b: Header;
  BEGIN DBF.Fill(SYSTEM.VAL(HeaderBytes, b), 0);
    b.magic[0] := "I"; b.magic[1] := "D"; b.magic[2] := "X"; b.magic[3] := "1";
    IF ~clean THEN b.dirty := 1 END;
    b.count := t.indexCount; b.records := t.recordCount;
    b.recordSize := t.recordSize; b.headerSize := t.headerSize;
    WriteAt(t.idx, 0, SYSTEM.VAL(HeaderBytes, b), IndexHeader)
  END WriteHeader;

  PROCEDURE ReadEntry(VAR t: Table; pos: INTEGER; VAR b: Entry);
    VAR i: INTEGER;
  BEGIN
    ReadAt(t.idx, IndexHeader+pos*IndexEntry, SYSTEM.VAL(EntryBytes, b), IndexEntry);
    IF res = OK THEN
      i := 0; WHILE (i <= MaxKey) & (b.key[i] # 0X) DO INC(i) END;
      IF (i > MaxKey) OR (b.number < 0) THEN res := Corrupt
      ELSIF b.number >= t.recordCount THEN res := Corrupt END
    END
  END ReadEntry;

  PROCEDURE Compare(key: ARRAY OF CHAR; b: Entry): INTEGER;
    VAR i, order: INTEGER;
  BEGIN i := 0;
    WHILE (i < MaxKey) & (key[i] # 0X) & (key[i] = b.key[i]) DO INC(i) END;
    order := ORD(key[i])-ORD(b.key[i])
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
    VAR lo, hi, mid, order: INTEGER; b: Entry;
  BEGIN lo := 0; hi := t.indexCount;
    WHILE (lo < hi) & (res = OK) DO
      mid := lo+(hi-lo) DIV 2;
      ReadEntry(t, mid, b);
      IF res = OK THEN
        order := Compare(key, b);
        IF (order > 0) OR ((order = 0) & (number > b.number)) THEN lo := mid+1
        ELSE hi := mid END
      END
    END
    RETURN lo
  END LowerBound;

  PROCEDURE InsertEntry(VAR t: Table; key: Key; number: INTEGER);
    VAR pos, i: INTEGER; b: Entry;
  BEGIN
    IF t.indexCount >= (7FFFFFFFH-IndexHeader) DIV IndexEntry THEN res := Overflow
    ELSE pos := LowerBound(t, key, number); i := t.indexCount;
      WHILE (i > pos) & (res = OK) DO
        ReadEntry(t, i-1, b);
        IF res = OK THEN WriteAt(t.idx, IndexHeader+i*IndexEntry, SYSTEM.VAL(EntryBytes, b), IndexEntry) END;
        DEC(i)
      END;
      IF res = OK THEN
        DBF.Fill(SYSTEM.VAL(EntryBytes, b), 0);
        b.key := key;
        b.number := number;
        WriteAt(t.idx, IndexHeader+pos*IndexEntry, SYSTEM.VAL(EntryBytes, b), IndexEntry);
        IF res = OK THEN INC(t.indexCount) END
      END
    END
  END InsertEntry;

  PROCEDURE RemoveEntry(VAR t: Table; number: INTEGER);
    VAR i, pos: INTEGER; b: Entry;
  BEGIN i := 0; pos := -1;
    WHILE (i < t.indexCount) & (pos < 0) & (res = OK) DO
      ReadEntry(t, i, b);
      IF res = OK THEN IF b.number = number THEN pos := i END
      END;
      INC(i)
    END;
    IF pos >= 0 THEN
      i := pos+1;
      WHILE (i < t.indexCount) & (res = OK) DO
        ReadEntry(t, i, b);
        IF res = OK THEN WriteAt(t.idx, IndexHeader+(i-1)*IndexEntry, SYSTEM.VAL(EntryBytes, b), IndexEntry) END;
        INC(i)
      END;
      IF res = OK THEN DEC(t.indexCount) END
    END
  END RemoveEntry;

  PROCEDURE Invalidate(VAR t: Table);
  BEGIN EXCL(t.flags, T.IndexValidBit); t.indexPos := -1;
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
        Drive.Sync(); IF Drive.res # Drive.OK THEN res := IOError ELSE INCL(t.flags, T.IndexValidBit) END
      END
    END
  END Finish;

  PROCEDURE Selected(VAR t: Table);
  BEGIN t.indexPos := -1 END Selected;

  PROCEDURE BeforeWrite(VAR t: Table): INTEGER;
  BEGIN res := OK;
    IF ~(T.IndexValidBit IN t.flags) THEN res := StaleIndex
    ELSE
      IF ~(T.DeletedBit IN t.flags) THEN MakeKey(t, t.indexKey) END;
      IF res = OK THEN Invalidate(t) END
    END
    RETURN res
  END BeforeWrite;

  PROCEDURE AfterWrite(VAR t: Table): INTEGER;
  BEGIN res := OK;
    RemoveEntry(t, t.recordNo);
    IF (res = OK) & ~(T.DeletedBit IN t.flags) THEN InsertEntry(t, t.indexKey, t.recordNo) END;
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
        DBF.DetachHooks(t); t.keyProc := NIL; EXCL(t.flags, T.IndexValidBit); t.indexPos := -1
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
    VAR saved: ARRAY MaxRecord OF BYTE; i, number, code: INTEGER; savedFlags: SET; key: Key; f: F.File;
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
          F.OpenExact(f, t.indexName);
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
              number := t.recordNo; savedFlags := t.flags * RecordFlags;
              IF T.LoadedBit IN savedFlags THEN saved := t.data END;
              t.indexCount := 0; t.indexPos := -1; t.keyProc := callback;
              Attach(t);
              IF res = OK THEN WriteHeader(t, FALSE) END;
              IF res = OK THEN Drive.Sync(); IF Drive.res # Drive.OK THEN res := IOError END
              END;
              i := 0;
              WHILE (i < t.recordCount) & (res = OK) DO
                ReadRecord(t, i);
                IF res = OK THEN
                  IF ~(T.DeletedBit IN t.flags) THEN
                    MakeKey(t, key);
                    IF res = OK THEN InsertEntry(t, key, i) END
                  END
                END; INC(i)
              END;
              IF res = OK THEN Finish(t) END;
              code := res;
              IF T.LoadedBit IN savedFlags THEN t.data := saved END;
              t.recordNo := number; t.flags := (t.flags - RecordFlags) + savedFlags;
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
      number, i, count, pos, code: INTEGER; savedFlags: SET;
      b: Entry;
  BEGIN number := t.recordNo; savedFlags := t.flags * RecordFlags;
    IF T.LoadedBit IN savedFlags THEN saved := t.data END;
    i := 0; count := 0;
    WHILE (i < t.recordCount) & (res = OK) DO
      ReadRecord(t, i);
      IF res = OK THEN
        IF ~(T.DeletedBit IN t.flags) THEN
          INC(count);
          MakeKey(t, key);
          IF res = OK THEN
            pos := LowerBound(t, key, i);
            IF res = OK THEN
              IF pos = t.indexCount THEN res := StaleIndex
              ELSE
                ReadEntry(t, pos, b);
                IF res = OK THEN
                  IF (Compare(key, b) # 0) OR (b.number # i) THEN res := StaleIndex END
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
    IF T.LoadedBit IN savedFlags THEN t.data := saved END;
    t.recordNo := number; t.flags := (t.flags - RecordFlags) + savedFlags;
    res := code
  END ValidateRecords;

  PROCEDURE Open*(VAR t: Table; callback: KeyProc);
    VAR h: Header; b: Entry; previous: Key; i, number, last, order, code: INTEGER;
  BEGIN Ready(t);
    IF res = OK THEN
      IF (t.beforeWrite # NIL) OR (t.afterWrite # NIL) OR (t.onClose # NIL) OR
        (t.onSelect # NIL) OR (callback = NIL) THEN res := BadArgument
      ELSE Init(t); SetName(t, t.dbf.name); F.OpenExact(t.idx, t.indexName);
        IF ~t.idx.open THEN
          IF Drive.res = Drive.NotFound THEN res := NoIndex ELSE res := IOError END
        ELSIF t.idx.size < IndexHeader THEN res := Corrupt
        ELSE
          ReadAt(t.idx, 0, SYSTEM.VAL(HeaderBytes, h), IndexHeader);
          IF res = OK THEN
            IF (h.magic[0] # "I") OR (h.magic[1] # "D") OR
              (h.magic[2] # "X") OR (h.magic[3] # "1") THEN res := Unsupported
            ELSIF h.dirty # 0 THEN res := StaleIndex
            ELSIF (h.count < 0) OR (h.records < 0) THEN res := Corrupt
            ELSE
              t.indexCount := h.count;
              IF (h.records # t.recordCount) OR
                (h.recordSize # t.recordSize) OR
                (h.headerSize # t.headerSize) THEN res := StaleIndex
              ELSIF (t.indexCount > t.recordCount) OR
                (t.indexCount > (t.idx.size-IndexHeader) DIV IndexEntry) THEN res := Corrupt
              ELSE
                i := 0; last := -1; previous := "";
                WHILE (i < t.indexCount) & (res = OK) DO
                  ReadEntry(t, i, b);
                  IF res = OK THEN
                    number := b.number; order := Compare(previous, b);
                    IF (i > 0) & ((order > 0) OR ((order = 0) & (last >= number))) THEN res := Corrupt
                    ELSE
                      previous := b.key; last := number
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
        IF res = OK THEN INCL(t.flags, T.IndexValidBit); t.indexPos := -1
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
      IF t.beforeWrite # BeforeWrite THEN res := NoIndex ELSIF ~(T.IndexValidBit IN t.flags) THEN res := StaleIndex END
    END
  END CheckAttached;

  PROCEDURE Read*(VAR t: Table; position: INTEGER);
    VAR b: Entry;
  BEGIN CheckAttached(t);
    IF res = OK THEN
      IF (position < 0) OR (position >= t.indexCount) THEN res := NotFound
      ELSE
        ReadEntry(t, position, b);
        IF res = OK THEN
          ReadRecord(t, b.number);
          IF res = OK THEN
            IF T.DeletedBit IN t.flags THEN res := StaleIndex; EXCL(t.flags, T.IndexValidBit)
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
    VAR n, pos: INTEGER; b: Entry;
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
  ASSERT(SYSTEM.SIZE(Header) = IndexHeader);
  ASSERT(SYSTEM.SIZE(Entry) = IndexEntry);
  ASSERT(SYSTEM.SIZE(KeyBytes) = SYSTEM.SIZE(Key));
  res := OK
END DBFIndex.
