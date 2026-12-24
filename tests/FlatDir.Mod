MODULE FlatDir;
  IMPORT D := FlatDrive, WatchDog, SYSTEM;
  CONST NameSize* = 20; MaxName* = NameSize - 1; MaxFileSize* = 7FFFFFFFH;
    RootMagic = 31584449H; LeafMagic = 3146414CH;
    Pointers = (D.SectorSize - 8) DIV 4;
    EntrySize = 32; Entries = (D.SectorSize - 8) DIV EntrySize;
  TYPE
    Name* = ARRAY NameSize OF CHAR;
    File* = RECORD
      name*: Name;
      size*, modified*, head*, pos*: INTEGER;
      sector, slot: INTEGER;
      open*: BOOLEAN
    END;
    DirectoryEntry = RECORD
      name: Name;
      size, modified, head: INTEGER
    END;
    DirectoryEntryPtr = POINTER TO DirectoryEntry;
    DirectoryPage = RECORD
      magic, next: INTEGER;
      entries: ARRAY Entries OF DirectoryEntry;
      reserved: ARRAY D.SectorSize - 8 - Entries * EntrySize OF BYTE
    END;
    DirectoryPtr = POINTER TO DirectoryPage;
  VAR empty: DirectoryEntry;

  PROCEDURE Page(sector: INTEGER): DirectoryPtr;
  BEGIN RETURN SYSTEM.VAL(DirectoryPtr, D.Address(sector)) END Page;

  PROCEDURE NameOK(name: ARRAY OF CHAR): BOOLEAN;
    VAR i: INTEGER; good: BOOLEAN;
  BEGIN i := 0; good := TRUE;
    WHILE name[i] # 0X DO
      IF (name[i] < " ") OR (name[i] = "/") OR (name[i] = "\") THEN good := FALSE END;
      INC(i)
    END
    RETURN good & (i > 0) & (i <= MaxName)
  END NameOK;

  PROCEDURE Find(name: ARRAY OF CHAR; VAR sector, slot: INTEGER): BOOLEAN;
    VAR at, steps, i: INTEGER; found, same: BOOLEAN; p: DirectoryPtr; entry: DirectoryEntryPtr;
  BEGIN at := D.directory; steps := 0; found := FALSE;
    WHILE (at # 0) & ~found & (D.res = D.OK) DO
      INC(steps);
      IF (steps >= D.capacity) OR ~D.CheckPage(at, D.DirectoryMagic) THEN D.SetResult(D.Corrupt)
      ELSE
        p := Page(at); slot := 0;
        WHILE (slot < Entries) & ~found DO
          entry := SYSTEM.VAL(DirectoryEntryPtr, SYSTEM.ADR(p.entries[slot]));
          i := 0; same := TRUE;
          WHILE (i < NameSize) & same DO
            same := entry.name[i] = name[i];
            IF same & (entry.name[i] = 0X) THEN i := NameSize ELSE INC(i) END
          END;
          IF same THEN found := TRUE; sector := at ELSE INC(slot) END
        END;
        IF ~found THEN at := p.next END
      END
    END;
    IF ~found & (D.res = D.OK) THEN D.SetResult(D.NotFound) END
    RETURN found
  END Find;

  PROCEDURE EmptySlot(VAR sector, slot: INTEGER): BOOLEAN;
    VAR at, last, steps: INTEGER; found: BOOLEAN; p: DirectoryPtr; entry: DirectoryEntryPtr;
  BEGIN at := D.directory; last := 0; steps := 0; found := FALSE;
    WHILE (at # 0) & ~found & (D.res = D.OK) DO
      INC(steps);
      IF (steps >= D.capacity) OR ~D.CheckPage(at, D.DirectoryMagic) THEN D.SetResult(D.Corrupt)
      ELSE
        p := Page(at); slot := 0;
        WHILE (slot < Entries) & ~found DO
          entry := SYSTEM.VAL(DirectoryEntryPtr, SYSTEM.ADR(p.entries[slot]));
          IF entry.name[0] = 0X THEN found := TRUE; sector := at ELSE INC(slot) END
        END;
        last := at;
        IF ~found THEN at := p.next END
      END
    END;
    IF ~found & (D.res = D.OK) THEN
      at := D.Allocate();
      IF at # 0 THEN
        p := Page(at); p.magic := D.DirectoryMagic; D.Dirty(at);
        p := Page(last); p.next := at; D.Dirty(last);
        sector := at; slot := 0; found := TRUE
      END
    END
    RETURN found
  END EmptySlot;

  PROCEDURE Init*(VAR f: File);
    (*Call before first use; never reinitialize an open file.*)
  BEGIN CLEAR(f); f.sector := -1; f.slot := -1 END Init;

  PROCEDURE LoadFile(VAR f: File; sector, slot: INTEGER);
    VAR p: DirectoryPtr; entry: DirectoryEntryPtr;
  BEGIN p := Page(sector);
    entry := SYSTEM.VAL(DirectoryEntryPtr, SYSTEM.ADR(p.entries[slot]));
    f.name := entry.name; f.size := entry.size; f.modified := entry.modified;
    f.head := entry.head; f.pos := 0; f.sector := sector; f.slot := slot;
    f.open := TRUE; D.Retain
  END LoadFile;

  PROCEDURE Valid*(VAR f: File): BOOLEAN;
    VAR good: BOOLEAN;
  BEGIN good := FALSE;
    IF ~D.mounted THEN D.SetResult(D.NotMounted)
    ELSIF ~f.open THEN D.SetResult(D.Closed)
    ELSE good := TRUE END
    RETURN good
  END Valid;

  PROCEDURE ReleaseFile(VAR f: File);
  BEGIN f.open := FALSE; D.Release END ReleaseFile;

  PROCEDURE Ready(VAR f: File): BOOLEAN;
  BEGIN D.SetResult(D.OK)
    RETURN Valid(f)
  END Ready;

  PROCEDURE Create*(VAR f: File; name: ARRAY OF CHAR): BOOLEAN;
    VAR sector, slot, i: INTEGER; p: DirectoryPtr; entry: DirectoryEntryPtr;
  BEGIN D.SetResult(D.OK);
    IF ~D.mounted THEN D.SetResult(D.NotMounted)
    ELSIF f.open THEN D.SetResult(D.Busy)
    ELSIF ~NameOK(name) THEN D.SetResult(D.BadName)
    ELSIF Find(name, sector, slot) THEN D.SetResult(D.Exists)
    ELSIF D.res = D.NotFound THEN
      D.SetResult(D.OK);
      IF EmptySlot(sector, slot) THEN
        p := Page(sector);
        entry := SYSTEM.VAL(DirectoryEntryPtr, SYSTEM.ADR(p.entries[slot]));
        entry^ := empty; i := 0;
        WHILE name[i] # 0X DO
          entry.name[i] := name[i]; INC(i)
        END;
        entry.modified := WatchDog.Seconds; D.Dirty(sector);
        LoadFile(f, sector, slot)
      END
    END
    RETURN D.res = D.OK
  END Create;

  PROCEDURE Open*(VAR f: File; name: ARRAY OF CHAR): BOOLEAN;
    VAR sector, slot: INTEGER;
    (*The caller must close an active file before reusing its record.*)
  BEGIN Init(f); D.SetResult(D.OK);
    IF ~D.mounted THEN D.SetResult(D.NotMounted)
    ELSIF ~NameOK(name) THEN D.SetResult(D.BadName)
    ELSIF Find(name, sector, slot) THEN
      LoadFile(f, sector, slot);
      IF (f.size < 0) OR ((f.head = 0) & (f.size > 0)) THEN D.SetResult(D.Corrupt)
      ELSIF (f.head # 0) & ~D.CheckPage(f.head, RootMagic) THEN D.SetResult(D.Corrupt) END;
      IF D.res # D.OK THEN ReleaseFile(f) END
    END
    RETURN D.res = D.OK
  END Open;

  PROCEDURE Update*(VAR e: File; size, modified, head: INTEGER);
    (*Preserve an existing short-write error while committing its metadata.*)
    VAR p: DirectoryPtr; entry: DirectoryEntryPtr;
  BEGIN
    IF Valid(e) THEN
      IF (size < 0) OR (head < 0) OR ((size > 0) & (head = 0)) THEN D.SetResult(D.BadArgument)
      ELSIF (head # 0) & ((head < 2) OR ~D.Valid(head)) THEN D.SetResult(D.BadArgument)
      ELSE
        p := Page(e.sector);
        entry := SYSTEM.VAL(DirectoryEntryPtr, SYSTEM.ADR(p.entries[e.slot]));
        entry.size := size; entry.modified := modified;
        entry.head := head; D.Dirty(e.sector);
        e.size := size; e.modified := modified; e.head := head
      END
    END
  END Update;

  PROCEDURE Remove*(VAR e: File): BOOLEAN;
    VAR p: DirectoryPtr;
  BEGIN D.SetResult(D.OK);
    IF Valid(e) THEN
      IF (e.head # 0) OR (e.size # 0) THEN D.SetResult(D.BadArgument)
      ELSE p := Page(e.sector); p.entries[e.slot] := empty; D.Dirty(e.sector); ReleaseFile(e)
      END
    END
    RETURN D.res = D.OK
  END Remove;
  PROCEDURE Close*(VAR f: File);
  BEGIN IF Ready(f) THEN IF D.Sync() THEN ReleaseFile(f) END END
  END Close;

  PROCEDURE DataSector(VAR f: File; number: INTEGER; grow: BOOLEAN): INTEGER;
    VAR root, previous, leaf, previousLeaf, page, slot, data, steps: INTEGER;
  BEGIN
    root := f.head; previous := 0; steps := number DIV Pointers DIV Pointers;
    IF (root = 0) & grow THEN
      root := D.Allocate();
      IF root # 0 THEN D.SetWord(root, 0, RootMagic); f.head := root; Update(f, f.size, f.modified, f.head) END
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

  PROCEDURE Seek*(VAR f: File; position: INTEGER): BOOLEAN;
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

  PROCEDURE Read*(VAR f: File; VAR data: ARRAY OF BYTE; count: INTEGER): INTEGER;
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

  PROCEDURE Write*(VAR f: File; data: ARRAY OF BYTE; count: INTEGER): INTEGER;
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
        IF done > 0 THEN f.modified := WatchDog.Seconds; Update(f, f.size, f.modified, f.head) END;
        IF (done < count) & (D.res = D.OK) THEN D.SetResult(D.TooLarge) END
      END
    END
    RETURN done
  END Write;

  PROCEDURE Delete*(name: ARRAY OF CHAR): BOOLEAN;
    VAR e: File;
      root, nextRoot, leaf, data, i, j, steps: INTEGER; good: BOOLEAN;
  BEGIN good := Open(e, name);
    IF good THEN
      root := e.head; steps := 0;
      WHILE (root # 0) & (D.res = D.OK) DO
        INC(steps);
        IF (steps >= D.capacity) OR ~D.CheckPage(root, RootMagic) THEN D.SetResult(D.Corrupt)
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
        Update(e, 0, e.modified, 0); good := Remove(e)
      END;
      IF e.open THEN ReleaseFile(e) END
    END
    RETURN D.res = D.OK
  END Delete;


BEGIN
  ASSERT(SYSTEM.SIZE(DirectoryEntry) = EntrySize);
  ASSERT(SYSTEM.SIZE(DirectoryPage) = D.SectorSize);
  CLEAR(empty)
END FlatDir.
