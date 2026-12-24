MODULE FlatFiles;
  IMPORT D := FlatDrive, Dir := FlatDir, WatchDog, SYSTEM;
  CONST
    MaxName* = Dir.MaxName; MaxFileSize* = 7FFFFFFFH;
    RootMagic = 31584449H; LeafMagic = 3146414CH;
    Pointers = (D.SectorSize - 8) DIV 4;
  TYPE
    Name* = Dir.Name;
    File* = POINTER TO FileDesc;
    FileDesc* = RECORD
      name*: Name;
      size*, modified*, pos*: INTEGER;
      head: INTEGER;
      entry: Dir.Entry;
      open: BOOLEAN;
      next: File
    END;
  VAR spare: File;

  PROCEDURE Get32(data: ARRAY OF BYTE; off: INTEGER): INTEGER;
    VAR hi, value: INTEGER;
  BEGIN hi := data[off + 3]; value := data[off];
    IF hi >= 128 THEN DEC(hi, 256) END
    RETURN value + data[off + 1] * 256 + data[off + 2] * 65536 + hi * 1000000H
  END Get32;

  PROCEDURE Put32(VAR data: ARRAY OF BYTE; off, value: INTEGER);
    VAR i: INTEGER;
  BEGIN
    FOR i := 0 TO 3 DO data[off + i] := value MOD 256; value := value DIV 256 END
  END Put32;

  PROCEDURE Handle(e: Dir.Entry): File;
    VAR f: File; i: INTEGER;
  BEGIN
    IF spare = NIL THEN NEW(f) ELSE f := spare; spare := f.next END;
    FOR i := 0 TO 31 DO f.name[i] := e.name[i] END;
    f.size := e.size; f.modified := e.modified; f.head := e.head;
    f.entry := e; f.pos := 0; f.open := TRUE
    RETURN f
  END Handle;

  PROCEDURE Drop(VAR e: Dir.Entry);
    VAR code: INTEGER;
  BEGIN code := D.res; Dir.Close(e); D.SetResult(code) END Drop;

  PROCEDURE Update(f: File);
  BEGIN Dir.Update(f.entry, f.size, f.modified, f.head) END Update;

  PROCEDURE Create*(name: ARRAY OF CHAR): File;
    VAR e: Dir.Entry; f: File;
  BEGIN f := NIL; e := Dir.Create(name);
    IF e # NIL THEN f := Handle(e) END
    RETURN f
  END Create;

  PROCEDURE Open*(name: ARRAY OF CHAR): File;
    VAR e: Dir.Entry; f: File;
  BEGIN f := NIL; e := Dir.Open(name);
    IF e # NIL THEN
      IF (e.size < 0) OR ((e.head = 0) & (e.size > 0)) THEN D.SetResult(D.Corrupt)
      ELSIF (e.head # 0) & ~D.CheckPage(e.head, RootMagic) THEN D.SetResult(D.Corrupt)
      END;
      IF D.res = D.OK THEN f := Handle(e) ELSE Drop(e) END
    END
    RETURN f
  END Open;

  PROCEDURE Ready(f: File): BOOLEAN;
  BEGIN D.SetResult(D.OK);
    IF ~D.IsMounted() THEN D.SetResult(D.NotMounted)
    ELSIF (f = NIL) OR ~f.open THEN D.SetResult(D.Closed)
    ELSE
      IF ~Dir.Valid(f.entry) THEN f.open := FALSE END
    END
    RETURN D.res = D.OK
  END Ready;

  PROCEDURE Close*(VAR f: File);
  BEGIN
    IF Ready(f) THEN
      IF D.Sync() THEN
        Dir.Close(f.entry);
        IF D.res = D.OK THEN
          f.open := FALSE; f.next := spare; spare := f; f := NIL
        END
      END
    END
  END Close;

  PROCEDURE DataSector(f: File; number: INTEGER; grow: BOOLEAN): INTEGER;
    VAR root, previous, leaf, previousLeaf, page, slot, data, steps: INTEGER;
  BEGIN
    root := f.head; previous := 0; steps := number DIV Pointers DIV Pointers;
    IF (root = 0) & grow THEN
      root := D.Allocate();
      IF root # 0 THEN D.SetWord(root, 0, RootMagic); f.head := root; Update(f) END
    END;
    WHILE (root # 0) & (steps > 0) & (D.res = D.OK) DO
      IF D.CheckPage(root, RootMagic) THEN
        page := D.Word(root, 4);
        IF (page = 0) & grow THEN
          page := D.Allocate();
          IF page # 0 THEN D.SetWord(page, 0, RootMagic); D.SetWord(root, 4, page) END
        END;
        previous := root; root := page; DEC(steps)
      END
    END;
    data := 0;
    IF (root # 0) & (D.res = D.OK) THEN
      IF D.CheckPage(root, RootMagic) THEN
        slot := (number DIV Pointers) MOD Pointers;
        leaf := D.Word(root, 8 + slot * 4);
        IF (leaf = 0) & grow THEN
          previousLeaf := 0;
          IF slot > 0 THEN previousLeaf := D.Word(root, 8 + (slot - 1) * 4)
          ELSIF previous # 0 THEN previousLeaf := D.Word(previous, 8 + (Pointers - 1) * 4)
          END;
          IF number >= Pointers THEN
            IF (previousLeaf = 0) OR ~D.CheckPage(previousLeaf, LeafMagic) THEN D.SetResult(D.Corrupt)
            ELSIF D.Word(previousLeaf, 4) # 0 THEN D.SetResult(D.Corrupt)
            END
          END;
          IF D.res = D.OK THEN
            leaf := D.Allocate();
            IF leaf # 0 THEN
              D.SetWord(leaf, 0, LeafMagic);
              IF previousLeaf # 0 THEN D.SetWord(previousLeaf, 4, leaf) END;
              D.SetWord(root, 8 + slot * 4, leaf)
            END
          END
        END;
        IF (leaf # 0) & (D.res = D.OK) THEN
          IF D.CheckPage(leaf, LeafMagic) THEN
            slot := number MOD Pointers; data := D.Word(leaf, 8 + slot * 4);
            IF (data = 0) & grow THEN
              data := D.Allocate(); IF data # 0 THEN D.SetWord(leaf, 8 + slot * 4, data) END
            END;
            IF (data # 0) & ((data < 2) OR ~D.Valid(data)) THEN data := 0; D.SetResult(D.Corrupt) END
          END
        END
      END
    END;
    IF (data = 0) & (D.res = D.OK) THEN D.SetResult(D.Corrupt) END
    RETURN data
  END DataSector;

  PROCEDURE Seek*(f: File; position: INTEGER): BOOLEAN;
    VAR sector: INTEGER;
  BEGIN
    IF Ready(f) THEN
      IF (position < 0) OR (position > f.size) THEN D.SetResult(D.BadArgument)
      ELSE
        IF position < f.size THEN sector := DataSector(f, position DIV D.SectorSize, FALSE)
        ELSIF position > 0 THEN sector := DataSector(f, (position - 1) DIV D.SectorSize, FALSE)
        END;
        IF D.res = D.OK THEN f.pos := position END
      END
    END
    RETURN D.res = D.OK
  END Seek;

  PROCEDURE Read*(f: File; VAR data: ARRAY OF BYTE; count: INTEGER): INTEGER;
    VAR done, n, sector, off, chunk: INTEGER;
  BEGIN done := 0;
    IF Ready(f) THEN
      IF (count < 0) OR (count > LEN(data)) THEN D.SetResult(D.BadArgument)
      ELSE
        n := count; IF n > f.size - f.pos THEN n := f.size - f.pos END;
        WHILE (done < n) & (D.res = D.OK) DO
          sector := DataSector(f, f.pos DIV D.SectorSize, FALSE);
          IF sector # 0 THEN
            off := f.pos MOD D.SectorSize;
            chunk := D.SectorSize - off; IF chunk > n - done THEN chunk := n - done END;
            D.ReadBytes(sector, off, data, done, chunk);
            INC(done, chunk); INC(f.pos, chunk)
          END
        END;
        IF (done < count) & (D.res = D.OK) THEN D.SetResult(D.EndOfFile) END
      END
    END
    RETURN done
  END Read;

  PROCEDURE Write*(f: File; data: ARRAY OF BYTE; count: INTEGER): INTEGER;
    VAR done, n, sector, off, chunk: INTEGER;
  BEGIN done := 0;
    IF Ready(f) THEN
      IF (count < 0) OR (count > LEN(data)) THEN D.SetResult(D.BadArgument)
      ELSE
        n := count; IF n > MaxFileSize - f.pos THEN n := MaxFileSize - f.pos END;
        WHILE (done < n) & (D.res = D.OK) DO
          sector := DataSector(f, f.pos DIV D.SectorSize, TRUE);
          IF sector # 0 THEN
            off := f.pos MOD D.SectorSize;
            chunk := D.SectorSize - off; IF chunk > n - done THEN chunk := n - done END;
            D.WriteBytes(sector, off, data, done, chunk); INC(done, chunk); INC(f.pos, chunk);
            IF f.pos > f.size THEN f.size := f.pos END
          END
        END;
        IF done > 0 THEN f.modified := WatchDog.Seconds; Update(f) END;
        IF (done < count) & (D.res = D.OK) THEN D.SetResult(D.TooLarge) END
      END
    END
    RETURN done
  END Write;

  PROCEDURE Delete*(name: ARRAY OF CHAR): BOOLEAN;
    VAR e: Dir.Entry;
      root, nextRoot, leaf, data, i, j, steps: INTEGER; good: BOOLEAN;
  BEGIN e := Dir.Open(name);
    IF e # NIL THEN
      root := e.head; steps := 0;
      WHILE (root # 0) & (D.res = D.OK) DO
        INC(steps);
        IF (steps >= D.Capacity()) OR ~D.CheckPage(root, RootMagic) THEN D.SetResult(D.Corrupt)
        ELSE
          nextRoot := D.Word(root, 4); i := 0;
          WHILE (i < Pointers) & (D.res = D.OK) DO
            leaf := D.Word(root, 8 + i * 4);
            IF leaf # 0 THEN
              IF D.CheckPage(leaf, LeafMagic) THEN
                j := 0;
                WHILE (j < Pointers) & (D.res = D.OK) DO
                  data := D.Word(leaf, 8 + j * 4);
                  IF data # 0 THEN
                    IF (data >= 2) & D.Valid(data) THEN D.Free(data) ELSE D.SetResult(D.Corrupt) END
                  END;
                  INC(j)
                END;
                IF D.res = D.OK THEN D.Free(leaf) END
              END
            END;
            INC(i)
          END;
          IF D.res = D.OK THEN D.Free(root); root := nextRoot END
        END
      END;
      IF D.res = D.OK THEN
        Dir.Update(e, 0, e.modified, 0); good := Dir.Remove(e)
      END;
      IF e # NIL THEN Drop(e) END
    END
    RETURN D.res = D.OK
  END Delete;

  PROCEDURE ReadByte*(f: File; VAR value: BYTE): BOOLEAN;
    VAR b: ARRAY 1 OF BYTE; n: INTEGER;
  BEGIN n := Read(f, b, 1); IF n = 1 THEN value := b[0] END
    RETURN n = 1
  END ReadByte;

  PROCEDURE WriteByte*(f: File; value: BYTE): BOOLEAN;
    VAR b: ARRAY 1 OF BYTE; n: INTEGER;
  BEGIN b[0] := value; n := Write(f, b, 1)
    RETURN n = 1
  END WriteByte;

  PROCEDURE ReadInt*(f: File; VAR value: INTEGER): BOOLEAN;
    VAR b: ARRAY 4 OF BYTE; n: INTEGER;
  BEGIN n := 0;
    IF Ready(f) THEN
      IF f.size - f.pos < 4 THEN D.SetResult(D.EndOfFile)
      ELSE n := Read(f, b, 4); IF n = 4 THEN value := Get32(b, 0) END
      END
    END
    RETURN n = 4
  END ReadInt;

  PROCEDURE WriteInt*(f: File; value: INTEGER): BOOLEAN;
    VAR b: ARRAY 4 OF BYTE; n: INTEGER;
  BEGIN Put32(b, 0, value); n := Write(f, b, 4)
    RETURN n = 4
  END WriteInt;

  PROCEDURE ReadChar*(f: File; VAR value: CHAR): BOOLEAN;
    VAR b: BYTE; good: BOOLEAN;
  BEGIN good := ReadByte(f, b); IF good THEN value := CHR(b) END
    RETURN good
  END ReadChar;

  PROCEDURE WriteChar*(f: File; value: CHAR): BOOLEAN;
    VAR b: BYTE;
  BEGIN b := ORD(value)
    RETURN WriteByte(f, b)
  END WriteChar;

  PROCEDURE ReadBoolean*(f: File; VAR value: BOOLEAN): BOOLEAN;
    VAR b: BYTE; good: BOOLEAN;
  BEGIN good := ReadByte(f, b);
    IF good THEN
      IF b > 1 THEN D.SetResult(D.Corrupt); good := FALSE ELSE value := b = 1 END
    END
    RETURN good
  END ReadBoolean;

  PROCEDURE WriteBoolean*(f: File; value: BOOLEAN): BOOLEAN;
    VAR b: BYTE;
  BEGIN IF value THEN b := 1 ELSE b := 0 END
    RETURN WriteByte(f, b)
  END WriteBoolean;

  PROCEDURE ReadReal*(f: File; VAR value: REAL): BOOLEAN;
    VAR bits: INTEGER; good: BOOLEAN;
  BEGIN good := ReadInt(f, bits); IF good THEN value := SYSTEM.VAL(REAL, bits) END
    RETURN good
  END ReadReal;

  PROCEDURE WriteReal*(f: File; value: REAL): BOOLEAN;
  BEGIN RETURN WriteInt(f, SYSTEM.VAL(INTEGER, value)) END WriteReal;

  PROCEDURE ReadSet*(f: File; VAR value: SET): BOOLEAN;
    VAR bits: INTEGER; good: BOOLEAN;
  BEGIN good := ReadInt(f, bits); IF good THEN value := SYSTEM.VAL(SET, bits) END
    RETURN good
  END ReadSet;

  PROCEDURE WriteSet*(f: File; value: SET): BOOLEAN;
  BEGIN RETURN WriteInt(f, SYSTEM.VAL(INTEGER, value)) END WriteSet;

BEGIN spare := NIL
END FlatFiles.
