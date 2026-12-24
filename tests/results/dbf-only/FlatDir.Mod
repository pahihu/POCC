MODULE FlatDir;
  IMPORT D := FlatDrive, WatchDog, SYSTEM;
  CONST NameSize* = 20; MaxName* = NameSize - 1; MaxFileSize* = 7FFFFFFFH;
    RootMagic = 31584449H; LeafMagic = 3146414CH;
    Pointers = (D.SectorSize - 8) DIV 4;
    EntrySize = 32; Entries = (D.SectorSize - 8) DIV EntrySize;
  TYPE
    Name* = ARRAY NameSize OF CHAR;
    Entry* = POINTER TO EntryDesc;
    EntryDesc* = RECORD
      name*: Name;
      size*, modified*, head*, pos*: INTEGER;
      sector, slot: INTEGER;
      active: BOOLEAN;
      next: Entry
    END;
    File* = Entry; FileDesc* = EntryDesc;
    DirectoryEntry = RECORD
      name: Name;
      size, modified, head: INTEGER
    END;
    DirectoryPage = RECORD
      magic, next: INTEGER;
      entries: ARRAY Entries OF DirectoryEntry;
      reserved: ARRAY D.SectorSize - 8 - Entries * EntrySize OF BYTE
    END;
    DirectoryPtr = POINTER TO DirectoryPage;
  VAR opened, spare: Entry; empty: DirectoryEntry;

  PROCEDURE Page(sector: INTEGER): DirectoryPtr;
  BEGIN RETURN SYSTEM.VAL(DirectoryPtr, D.Address(sector)) END Page;

  PROCEDURE NameOK(name: ARRAY OF CHAR): BOOLEAN;
    VAR i: INTEGER; good: BOOLEAN;
  BEGIN i := 0; good := TRUE;
    WHILE (i < LEN(name)) & (name[i] # 0X) DO
      IF (name[i] < " ") OR (name[i] = "/") OR (name[i] = "\") THEN good := FALSE END;
      INC(i)
    END
    RETURN good & (i > 0) & (i <= MaxName)
  END NameOK;

  PROCEDURE Find(name: ARRAY OF CHAR; VAR sector, slot: INTEGER): BOOLEAN;
    VAR at, steps, i: INTEGER; found, same: BOOLEAN; p: DirectoryPtr;
  BEGIN at := D.directory; steps := 0; found := FALSE;
    WHILE (at # 0) & ~found & (D.res = D.OK) DO
      INC(steps);
      IF (steps >= D.capacity) OR ~D.CheckPage(at, D.DirectoryMagic) THEN D.SetResult(D.Corrupt)
      ELSE
        p := Page(at); slot := 0;
        WHILE (slot < Entries) & ~found DO
          i := 0; same := TRUE;
          WHILE (i < NameSize) & same DO
            IF i < LEN(name) THEN same := p.entries[slot].name[i] = name[i]
            ELSE same := p.entries[slot].name[i] = 0X
            END;
            IF same & (p.entries[slot].name[i] = 0X) THEN i := NameSize ELSE INC(i) END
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
    VAR at, last, steps: INTEGER; found: BOOLEAN; p: DirectoryPtr;
  BEGIN at := D.directory; last := 0; steps := 0; found := FALSE;
    WHILE (at # 0) & ~found & (D.res = D.OK) DO
      INC(steps);
      IF (steps >= D.capacity) OR ~D.CheckPage(at, D.DirectoryMagic) THEN D.SetResult(D.Corrupt)
      ELSE
        p := Page(at); slot := 0;
        WHILE (slot < Entries) & ~found DO
          IF p.entries[slot].name[0] = 0X THEN found := TRUE; sector := at ELSE INC(slot) END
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

  PROCEDURE InUse(sector, slot: INTEGER): BOOLEAN;
    VAR e: Entry;
  BEGIN e := opened;
    WHILE (e # NIL) & ((e.sector # sector) OR (e.slot # slot)) DO e := e.next END
    RETURN e # NIL
  END InUse;

  PROCEDURE Lease(sector, slot: INTEGER): Entry;
    VAR e: Entry; p: DirectoryPtr; i: INTEGER;
  BEGIN
    IF spare = NIL THEN NEW(e) ELSE e := spare; spare := e.next END;
    p := Page(sector);
    FOR i := 0 TO NameSize - 1 DO e.name[i] := p.entries[slot].name[i] END;
    e.size := p.entries[slot].size; e.modified := p.entries[slot].modified;
    e.head := p.entries[slot].head; e.pos := 0; e.sector := sector; e.slot := slot;
    e.active := TRUE; e.next := opened; opened := e; D.Retain
    RETURN e
  END Lease;

  PROCEDURE Valid*(e: Entry): BOOLEAN;
    VAR good: BOOLEAN;
  BEGIN good := FALSE;
    IF ~D.mounted THEN D.SetResult(D.NotMounted)
    ELSIF (e = NIL) OR ~e.active THEN D.SetResult(D.Closed)
    ELSE good := TRUE
    END
    RETURN good
  END Valid;

  PROCEDURE ReleaseEntry(VAR e: Entry);
    VAR p, q: Entry;
  BEGIN D.SetResult(D.OK);
    IF Valid(e) THEN
      p := NIL; q := opened;
      WHILE (q # NIL) & (q # e) DO p := q; q := q.next END;
      IF q = NIL THEN D.SetResult(D.Closed)
      ELSE
        IF p = NIL THEN opened := e.next ELSE p.next := e.next END;
        e.active := FALSE; e.next := spare; spare := e; e := NIL; D.Release
      END
    END
  END ReleaseEntry;

  PROCEDURE Drop(VAR e: Entry);
    VAR code: INTEGER;
  BEGIN code := D.res; ReleaseEntry(e); D.SetResult(code) END Drop;

  PROCEDURE Ready(f: File): BOOLEAN;
  BEGIN D.SetResult(D.OK)
    RETURN Valid(f)
  END Ready;

  PROCEDURE Create*(name: ARRAY OF CHAR): Entry;
    VAR sector, slot, i: INTEGER; p: DirectoryPtr; e: Entry;
  BEGIN D.SetResult(D.OK); e := NIL;
    IF ~D.mounted THEN D.SetResult(D.NotMounted)
    ELSIF ~NameOK(name) THEN D.SetResult(D.BadName)
    ELSIF Find(name, sector, slot) THEN D.SetResult(D.Exists)
    ELSIF D.res = D.NotFound THEN
      D.SetResult(D.OK);
      IF EmptySlot(sector, slot) THEN
        p := Page(sector); p.entries[slot] := empty; i := 0;
        WHILE (i < MaxName) & (i < LEN(name)) & (name[i] # 0X) DO
          p.entries[slot].name[i] := name[i]; INC(i)
        END;
        p.entries[slot].modified := WatchDog.Seconds; D.Dirty(sector);
        e := Lease(sector, slot)
      END
    END
    RETURN e
  END Create;

  PROCEDURE Open*(name: ARRAY OF CHAR): Entry;
    VAR sector, slot: INTEGER; e: Entry;
  BEGIN D.SetResult(D.OK); e := NIL;
    IF ~D.mounted THEN D.SetResult(D.NotMounted)
    ELSIF ~NameOK(name) THEN D.SetResult(D.BadName)
    ELSIF Find(name, sector, slot) THEN
      IF InUse(sector, slot) THEN D.SetResult(D.Busy)
      ELSE e := Lease(sector, slot);
        IF (e.size < 0) OR ((e.head = 0) & (e.size > 0)) THEN D.SetResult(D.Corrupt)
        ELSIF (e.head # 0) & ~D.CheckPage(e.head, RootMagic) THEN D.SetResult(D.Corrupt) END;
        IF D.res # D.OK THEN Drop(e) END
      END
    END
    RETURN e
  END Open;

  PROCEDURE Update*(e: Entry; size, modified, head: INTEGER);
    (*Preserve an existing short-write error while committing its metadata.*)
    VAR p: DirectoryPtr;
  BEGIN
    IF Valid(e) THEN
      IF (size < 0) OR (head < 0) OR ((size > 0) & (head = 0)) THEN D.SetResult(D.BadArgument)
      ELSIF (head # 0) & ((head < 2) OR ~D.Valid(head)) THEN D.SetResult(D.BadArgument)
      ELSE
        p := Page(e.sector);
        p.entries[e.slot].size := size; p.entries[e.slot].modified := modified;
        p.entries[e.slot].head := head; D.Dirty(e.sector);
        e.size := size; e.modified := modified; e.head := head
      END
    END
  END Update;

  PROCEDURE Remove*(VAR e: Entry): BOOLEAN;
    VAR p: DirectoryPtr;
  BEGIN D.SetResult(D.OK);
    IF Valid(e) THEN
      IF (e.head # 0) OR (e.size # 0) THEN D.SetResult(D.BadArgument)
      ELSE p := Page(e.sector); p.entries[e.slot] := empty; D.Dirty(e.sector); ReleaseEntry(e)
      END
    END
    RETURN D.res = D.OK
  END Remove;
  PROCEDURE Close*(VAR f: File);
  BEGIN IF Ready(f) THEN IF D.Sync() THEN ReleaseEntry(f) END END
  END Close;

  PROCEDURE DataSector(f: File; number: INTEGER; grow: BOOLEAN): INTEGER;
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
        IF done > 0 THEN f.modified := WatchDog.Seconds; Update(f, f.size, f.modified, f.head) END;
        IF (done < count) & (D.res = D.OK) THEN D.SetResult(D.TooLarge) END
      END
    END
    RETURN done
  END Write;

  PROCEDURE Delete*(name: ARRAY OF CHAR): BOOLEAN;
    VAR e: Entry;
      root, nextRoot, leaf, data, i, j, steps: INTEGER; good: BOOLEAN;
  BEGIN e := Open(name);
    IF e # NIL THEN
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
      IF e # NIL THEN Drop(e) END
    END
    RETURN D.res = D.OK
  END Delete;


BEGIN
  ASSERT(SYSTEM.SIZE(DirectoryEntry) = EntrySize);
  ASSERT(SYSTEM.SIZE(DirectoryPage) = D.SectorSize);
  CLEAR(empty); opened := NIL; spare := NIL
END FlatDir.
