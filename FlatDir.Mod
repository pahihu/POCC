MODULE FlatDir;
  IMPORT D := FlatDrive, WatchDog, SYSTEM;
  CONST MaxName* = 31; EntrySize = 64; Entries = (D.SectorSize - 8) DIV EntrySize;
  TYPE
    Name* = ARRAY 32 OF CHAR;
    Entry* = POINTER TO EntryDesc;
    EntryDesc* = RECORD
      name*: Name;
      size*, modified*, head*: INTEGER;
      sector, slot: INTEGER;
      active: BOOLEAN;
      next: Entry
    END;
    DirectoryEntry = RECORD
      name: Name;
      size, modified, head: INTEGER;
      reserved: ARRAY 20 OF BYTE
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
  BEGIN at := D.DirectoryHead(); steps := 0; found := FALSE;
    WHILE (at # 0) & ~found & (D.res = D.OK) DO
      INC(steps);
      IF (steps >= D.Capacity()) OR ~D.CheckPage(at, D.DirectoryMagic) THEN D.SetResult(D.Corrupt)
      ELSE
        p := Page(at); slot := 0;
        WHILE (slot < Entries) & ~found DO
          i := 0; same := TRUE;
          WHILE (i < 32) & same DO
            IF i < LEN(name) THEN same := p.entries[slot].name[i] = name[i]
            ELSE same := p.entries[slot].name[i] = 0X
            END;
            IF same & (p.entries[slot].name[i] = 0X) THEN i := 32 ELSE INC(i) END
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
  BEGIN at := D.DirectoryHead(); last := 0; steps := 0; found := FALSE;
    WHILE (at # 0) & ~found & (D.res = D.OK) DO
      INC(steps);
      IF (steps >= D.Capacity()) OR ~D.CheckPage(at, D.DirectoryMagic) THEN D.SetResult(D.Corrupt)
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
    FOR i := 0 TO 31 DO e.name[i] := p.entries[slot].name[i] END;
    e.size := p.entries[slot].size; e.modified := p.entries[slot].modified;
    e.head := p.entries[slot].head; e.sector := sector; e.slot := slot;
    e.active := TRUE; e.next := opened; opened := e; D.Retain
    RETURN e
  END Lease;

  PROCEDURE Valid*(e: Entry): BOOLEAN;
    VAR good: BOOLEAN;
  BEGIN good := FALSE;
    IF ~D.IsMounted() THEN D.SetResult(D.NotMounted)
    ELSIF (e = NIL) OR ~e.active THEN D.SetResult(D.Closed)
    ELSE good := TRUE
    END
    RETURN good
  END Valid;

  PROCEDURE Create*(name: ARRAY OF CHAR): Entry;
    VAR sector, slot, i: INTEGER; p: DirectoryPtr; e: Entry;
  BEGIN D.SetResult(D.OK); e := NIL;
    IF ~D.IsMounted() THEN D.SetResult(D.NotMounted)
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
    IF ~D.IsMounted() THEN D.SetResult(D.NotMounted)
    ELSIF ~NameOK(name) THEN D.SetResult(D.BadName)
    ELSIF Find(name, sector, slot) THEN
      IF InUse(sector, slot) THEN D.SetResult(D.Busy) ELSE e := Lease(sector, slot) END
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

  PROCEDURE Close*(VAR e: Entry);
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
  END Close;

  PROCEDURE Remove*(VAR e: Entry): BOOLEAN;
    VAR p: DirectoryPtr;
  BEGIN D.SetResult(D.OK);
    IF Valid(e) THEN
      IF (e.head # 0) OR (e.size # 0) THEN D.SetResult(D.BadArgument)
      ELSE p := Page(e.sector); p.entries[e.slot] := empty; D.Dirty(e.sector); Close(e)
      END
    END
    RETURN D.res = D.OK
  END Remove;
BEGIN
  ASSERT(SYSTEM.SIZE(DirectoryEntry) = EntrySize);
  ASSERT(SYSTEM.SIZE(DirectoryPage) = D.SectorSize);
  CLEAR(empty); opened := NIL; spare := NIL
END FlatDir.
