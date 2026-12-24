MODULE FlatDir;
  IMPORT D := FlatDrive, FilePrefix, WatchDog, SYSTEM;
  CONST NameSize* = 20; MaxName* = NameSize - 1; MaxFileSize* = 7FFFFFFFH;
    RootMagic = 31584449H; LeafMagic = 3146414CH;
    RootPointers = (D.SectorSize - 12) DIV 4;
    LeafPointers = (D.SectorSize - 8) DIV 4;
    EntrySize = 32; Entries = (D.SectorSize - 8) DIV EntrySize;
  TYPE
    Name* = ARRAY NameSize OF CHAR;
    Checkpoint* = PROCEDURE;
    File* = RECORD
      name*: Name;
      size*, modified*, head*, pos*: INTEGER;
      sector, slot: INTEGER;
      root, rootIndex, leaf, leafIndex: INTEGER;
      open*: BOOLEAN
    END;
    RootPage = RECORD
      magic, next, previous: INTEGER;
      leaves: ARRAY RootPointers OF INTEGER
    END;
    RootPtr = POINTER TO RootPage;
    LeafPage = RECORD
      magic, next: INTEGER;
      sectors: ARRAY LeafPointers OF INTEGER
    END;
    LeafPtr = POINTER TO LeafPage;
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

  PROCEDURE Root(sector: INTEGER): RootPtr;
  BEGIN RETURN SYSTEM.VAL(RootPtr, D.Address(sector)) END Root;

  PROCEDURE Leaf(sector: INTEGER): LeafPtr;
  BEGIN RETURN SYSTEM.VAL(LeafPtr, D.Address(sector)) END Leaf;

  PROCEDURE CheckRoot(sector: INTEGER): BOOLEAN;
    VAR good: BOOLEAN; p: RootPtr;
  BEGIN good := (sector >= 2) & D.Valid(sector);
    IF good THEN p := Root(sector); good := p.magic = RootMagic END;
    IF ~good THEN D.SetResult(D.Corrupt) END
    RETURN good
  END CheckRoot;

  PROCEDURE CheckLeaf(sector: INTEGER): BOOLEAN;
    VAR good: BOOLEAN; p: LeafPtr;
  BEGIN good := (sector >= 2) & D.Valid(sector);
    IF good THEN p := Leaf(sector); good := p.magic = LeafMagic END;
    IF ~good THEN D.SetResult(D.Corrupt) END
    RETURN good
  END CheckLeaf;

  PROCEDURE ResetIndex(VAR f: File);
  BEGIN f.root := 0; f.rootIndex := 0; f.leaf := 0; f.leafIndex := 0 END ResetIndex;

  PROCEDURE NameOK*(name: ARRAY OF CHAR): BOOLEAN;
    VAR i: INTEGER; good: BOOLEAN;
  BEGIN i := 0; good := TRUE;
    WHILE (i < LEN(name)) & (i <= MaxName) & (name[i] # 0X) DO
      IF (name[i] < " ") OR (name[i] = "/") OR (name[i] = "\") THEN good := FALSE END;
      INC(i)
    END
    RETURN good & (i > 0) & (i <= MaxName) & (i < LEN(name))
  END NameOK;

  PROCEDURE CopyName*(name: ARRAY OF CHAR; VAR target: Name);
    VAR i: INTEGER;
  BEGIN i := 0;
    WHILE (i < MaxName) & (i < LEN(name)) & (name[i] # 0X) DO
      target[i] := name[i]; INC(i)
    END;
    target[i] := 0X
  END CopyName;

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
    ResetIndex(f); f.open := TRUE; D.Retain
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

  PROCEDURE Create*(VAR f: File; name: ARRAY OF CHAR);
    VAR sector, slot: INTEGER; p: DirectoryPtr; entry: DirectoryEntryPtr;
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
        entry^ := empty; CopyName(name, entry.name);
        entry.modified := WatchDog.Seconds; D.Dirty(sector);
        LoadFile(f, sector, slot)
      END
    END
  END Create;

  PROCEDURE CreateUnregistered*(VAR f: File; name: ARRAY OF CHAR);
  BEGIN D.SetResult(D.OK);
    IF ~D.mounted THEN D.SetResult(D.NotMounted)
    ELSIF f.open THEN D.SetResult(D.Busy)
    ELSIF (LEN(name) = 0) OR ((name[0] # 0X) & ~NameOK(name)) THEN
      D.SetResult(D.BadName)
    ELSE
      Init(f); CopyName(name, f.name); f.modified := WatchDog.Seconds;
      f.open := TRUE; D.Retain
    END
  END CreateUnregistered;

  PROCEDURE FindPrefixed(name: ARRAY OF CHAR; VAR sector, slot: INTEGER): BOOLEAN;
    VAR full: Name; prefix: FilePrefix.Name; i, j: INTEGER; found: BOOLEAN;
  BEGIN
    prefix[0] := 0X; found := FALSE;
    IF FilePrefix.source # NIL THEN FilePrefix.source(prefix) END;
    IF prefix[0] # 0X THEN
      j := 0;
      WHILE (j < LEN(prefix) - 1) & (prefix[j] # 0X) DO
        full[j] := prefix[j]; INC(j)
      END;
      full[j] := "."; INC(j); i := 0;
      WHILE (j < MaxName) & (name[i] # 0X) DO
        full[j] := name[i]; INC(i); INC(j)
      END;
      IF name[i] = 0X THEN
        full[j] := 0X;
        IF NameOK(full) THEN
          found := Find(full, sector, slot);
          IF D.res = D.NotFound THEN D.SetResult(D.OK) END
        END
      END
    END
    RETURN found
  END FindPrefixed;

  PROCEDURE OpenName(VAR f: File; name: ARRAY OF CHAR; usePrefix: BOOLEAN);
    VAR sector, slot: INTEGER;
    (*The caller must close an active file before reusing its record.*)
  BEGIN Init(f); D.SetResult(D.OK);
    IF ~D.mounted THEN D.SetResult(D.NotMounted)
    ELSIF ~NameOK(name) THEN D.SetResult(D.BadName)
    ELSIF (usePrefix & FindPrefixed(name, sector, slot)) OR
          ((D.res = D.OK) & Find(name, sector, slot)) THEN
      LoadFile(f, sector, slot);
      IF (f.size < 0) OR ((f.head = 0) & (f.size > 0)) THEN D.SetResult(D.Corrupt)
      ELSIF (f.head # 0) & ~CheckRoot(f.head) THEN D.SetResult(D.Corrupt) END;
      IF D.res # D.OK THEN ReleaseFile(f) END
    END
  END OpenName;

  PROCEDURE Open*(VAR f: File; name: ARRAY OF CHAR);
  BEGIN OpenName(f, name, TRUE)
  END Open;

  PROCEDURE OpenExact*(VAR f: File; name: ARRAY OF CHAR);
  BEGIN OpenName(f, name, FALSE)
  END OpenExact;

  PROCEDURE Update*(VAR e: File; size, modified, head: INTEGER);
    (*Preserve an existing short-write error while committing its metadata.*)
    VAR p: DirectoryPtr; entry: DirectoryEntryPtr;
  BEGIN
    IF Valid(e) THEN
      IF (size < 0) OR (head < 0) OR ((size > 0) & (head = 0)) THEN D.SetResult(D.BadArgument)
      ELSIF (head # 0) & ((head < 2) OR ~D.Valid(head)) THEN D.SetResult(D.BadArgument)
      ELSE
        IF e.sector >= 0 THEN
          p := Page(e.sector);
          entry := SYSTEM.VAL(DirectoryEntryPtr, SYSTEM.ADR(p.entries[e.slot]));
          entry.size := size; entry.modified := modified;
          entry.head := head; D.Dirty(e.sector)
        END;
        IF e.head # head THEN ResetIndex(e) END;
        e.size := size; e.modified := modified; e.head := head
      END
    END
  END Update;

  PROCEDURE Remove*(VAR e: File);
    VAR p: DirectoryPtr;
  BEGIN D.SetResult(D.OK);
    IF Valid(e) THEN
      IF (e.sector < 0) OR (e.head # 0) OR (e.size # 0) THEN D.SetResult(D.BadArgument)
      ELSE p := Page(e.sector); p.entries[e.slot] := empty; D.Dirty(e.sector); ReleaseFile(e)
      END
    END
  END Remove;
  PROCEDURE Close*(VAR f: File);
  BEGIN IF Ready(f) THEN D.Sync(); IF D.res = D.OK THEN ReleaseFile(f) END END
  END Close;

  PROCEDURE DataSector(VAR f: File; number: INTEGER; grow: BOOLEAN): INTEGER;
    VAR root, index, target, page, previous, leaf, previousLeaf, slot, data: INTEGER;
      r: RootPtr; l: LeafPtr;
  BEGIN
    (*Cache sector numbers, never addresses into the four-sector cache.*)
    target := number DIV LeafPointers DIV RootPointers;
    root := f.root; index := f.rootIndex; data := 0;
    IF root = 0 THEN root := f.head; index := 0 END;
    IF (root = 0) & grow THEN
      root := D.Allocate();
      IF root # 0 THEN
        r := Root(root); r.magic := RootMagic; D.Dirty(root);
        Update(f, f.size, f.modified, root)
      END
    END;
    WHILE (root # 0) & (index # target) & (D.res = D.OK) DO
      IF CheckRoot(root) THEN
        r := Root(root);
        IF index < target THEN
          page := r.next;
          IF (page = 0) & grow THEN
            page := D.Allocate();
            IF page # 0 THEN
              r := Root(page); r.magic := RootMagic; r.previous := root; D.Dirty(page);
              r := Root(root); r.next := page; D.Dirty(root)
            END
          END;
          IF (page # 0) & (D.res = D.OK) THEN
            IF CheckRoot(page) THEN
              r := Root(page); IF r.previous # root THEN D.SetResult(D.Corrupt) END
            END
          END;
          INC(index)
        ELSE
          page := r.previous;
          IF page # 0 THEN
            IF CheckRoot(page) THEN
              r := Root(page); IF r.next # root THEN D.SetResult(D.Corrupt) END
            END
          END;
          DEC(index)
        END;
        root := page
      END
    END;
    IF (root # 0) & (D.res = D.OK) THEN
      IF CheckRoot(root) THEN
        r := Root(root);
        IF (index = 0) & ((root # f.head) OR (r.previous # 0)) THEN D.SetResult(D.Corrupt)
        ELSE
          f.root := root; f.rootIndex := index;
          index := number DIV LeafPointers;
          IF (f.leaf # 0) & (f.leafIndex = index) THEN leaf := f.leaf
          ELSE
            slot := index MOD RootPointers; leaf := r.leaves[slot];
            IF (leaf = 0) & grow THEN
              previousLeaf := 0; previous := r.previous;
              IF slot > 0 THEN previousLeaf := r.leaves[slot - 1]
              ELSIF previous # 0 THEN
                IF CheckRoot(previous) THEN
                  r := Root(previous); previousLeaf := r.leaves[RootPointers - 1]
                END
              END;
              IF number >= LeafPointers THEN
                IF CheckLeaf(previousLeaf) THEN
                  l := Leaf(previousLeaf); IF l.next # 0 THEN D.SetResult(D.Corrupt) END
                END
              END;
              IF D.res = D.OK THEN
                leaf := D.Allocate();
                IF leaf # 0 THEN
                  l := Leaf(leaf); l.magic := LeafMagic; D.Dirty(leaf);
                  IF previousLeaf # 0 THEN l := Leaf(previousLeaf); l.next := leaf; D.Dirty(previousLeaf) END;
                  r := Root(root); r.leaves[slot] := leaf; D.Dirty(root)
                END
              END
            END
          END;
          IF (leaf # 0) & (D.res = D.OK) THEN
            IF CheckLeaf(leaf) THEN
              f.leaf := leaf; f.leafIndex := index;
              l := Leaf(leaf); slot := number MOD LeafPointers; data := l.sectors[slot];
              IF (data = 0) & grow THEN
                data := D.Allocate();
                IF data # 0 THEN l := Leaf(leaf); l.sectors[slot] := data; D.Dirty(leaf) END
              END;
              IF (data # 0) & ((data < 2) OR ~D.Valid(data)) THEN data := 0; D.SetResult(D.Corrupt) END
            END
          END
        END
      END
    END;
    IF (data = 0) & (D.res = D.OK) THEN D.SetResult(D.Corrupt) END
    RETURN data
  END DataSector;

  PROCEDURE Seek*(VAR f: File; position: INTEGER);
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

  PROCEDURE FreeDuringDelete(sector: INTEGER; checkpoint: Checkpoint);
  BEGIN
    D.Free(sector);
    (*The exact-name caller owns the file. Reacquire cache views after yielding.*)
    IF checkpoint # NIL THEN checkpoint; D.SetResult(D.OK) END
  END FreeDuringDelete;

  PROCEDURE FreeChain(root: INTEGER; checkpoint: Checkpoint);
    VAR nextRoot, previous, leaf, data, i, j, steps: INTEGER;
      r: RootPtr; l: LeafPtr;
  BEGIN previous := 0; steps := 0;
    WHILE (root # 0) & (D.res = D.OK) DO
      INC(steps);
      IF (steps >= D.capacity) OR ~CheckRoot(root) THEN D.SetResult(D.Corrupt)
      ELSE
        r := Root(root); nextRoot := r.next; i := 0;
        IF r.previous # previous THEN D.SetResult(D.Corrupt) END;
        WHILE (i < RootPointers) & (D.res = D.OK) DO
          r := Root(root); leaf := r.leaves[i];
          IF leaf # 0 THEN
            IF CheckLeaf(leaf) THEN
              j := 0;
              WHILE (j < LeafPointers) & (D.res = D.OK) DO
                l := Leaf(leaf); data := l.sectors[j];
                IF data # 0 THEN
                  IF (data >= 2) & D.Valid(data) THEN FreeDuringDelete(data, checkpoint) ELSE D.SetResult(D.Corrupt) END
                END;
                INC(j)
              END;
              IF D.res = D.OK THEN D.Free(leaf) END
            END
          END;
          INC(i)
        END;
        IF D.res = D.OK THEN D.Free(root); previous := root; root := nextRoot END
      END
    END
  END FreeChain;

  PROCEDURE InstallName*(VAR f: File; name: ARRAY OF CHAR): BOOLEAN;
    (*Publish a staged handle or rename a named one. The caller owns both names.*)
    VAR sector, slot, retired: INTEGER; p: DirectoryPtr; entry: DirectoryEntryPtr;
      found, installed: BOOLEAN;
  BEGIN installed := FALSE;
    IF Ready(f) THEN
      IF ~NameOK(name) THEN D.SetResult(D.BadName)
      ELSE
        retired := 0; found := Find(name, sector, slot);
        IF found THEN
          p := Page(sector); retired := p.entries[slot].head
        ELSIF D.res = D.NotFound THEN
          D.SetResult(D.OK);
          IF f.sector >= 0 THEN sector := f.sector; slot := f.slot; found := TRUE
          ELSE found := EmptySlot(sector, slot)
          END
        END;
        IF found THEN D.Sync() END; (*flush staged data before exposing the name*)
        IF found & (D.res = D.OK) THEN
          IF (sector = f.sector) & (slot = f.slot) THEN retired := 0
          ELSIF f.sector >= 0 THEN
            p := Page(f.sector); p.entries[f.slot] := empty; D.Dirty(f.sector)
          END;
          CopyName(name, f.name); f.sector := sector; f.slot := slot;
          p := Page(sector);
          entry := SYSTEM.VAL(DirectoryEntryPtr, SYSTEM.ADR(p.entries[slot]));
          entry.name := f.name; entry.size := f.size; entry.modified := f.modified;
          entry.head := f.head; D.Dirty(sector);
          D.Sync(); installed := TRUE;
          IF (retired # 0) & (D.res = D.OK) THEN
            FreeChain(retired, NIL);
            IF D.res = D.OK THEN D.Sync() END
          END
        END
      END
    END
    RETURN installed
  END InstallName;

  PROCEDURE Purge*(VAR f: File);
    VAR retired: INTEGER;
  BEGIN
    IF Ready(f) THEN
      retired := f.head;
      Update(f, 0, WatchDog.Seconds, 0); f.pos := 0;
      IF (D.res = D.OK) & (retired # 0) THEN
        IF f.sector >= 0 THEN D.Sync() END;
        FreeChain(retired, NIL)
      END;
      IF D.res = D.OK THEN D.Sync() END
    END
  END Purge;

  PROCEDURE DeleteName(name: ARRAY OF CHAR; usePrefix: BOOLEAN; checkpoint: Checkpoint);
    VAR e: File; root: INTEGER;
  BEGIN OpenName(e, name, usePrefix);
    IF D.res = D.OK THEN
      root := e.head;
      IF checkpoint # NIL THEN
        (*Detach the directory entry before yielding with a partially freed chain.*)
        D.Retain;
        Update(e, 0, e.modified, 0);
        IF D.res = D.OK THEN Remove(e) END;
        IF D.res = D.OK THEN D.Sync END
      END;
      FreeChain(root, checkpoint);
      IF (D.res = D.OK) & (checkpoint = NIL) THEN
        Update(e, 0, e.modified, 0); Remove(e)
      END;
      IF e.open THEN ReleaseFile(e) END;
      IF checkpoint # NIL THEN D.Release END
    END
  END DeleteName;

  PROCEDURE Delete*(name: ARRAY OF CHAR);
  BEGIN DeleteName(name, TRUE, NIL)
  END Delete;

  PROCEDURE DeleteExact*(name: ARRAY OF CHAR; checkpoint: Checkpoint);
    (*A checkpoint may yield when the caller has exclusive access to this file.*)
  BEGIN DeleteName(name, FALSE, checkpoint)
  END DeleteExact;


BEGIN
  ASSERT(SYSTEM.SIZE(RootPage) = D.SectorSize);
  ASSERT(SYSTEM.SIZE(LeafPage) = D.SectorSize);
  ASSERT(SYSTEM.SIZE(DirectoryEntry) = EntrySize);
  ASSERT(SYSTEM.SIZE(DirectoryPage) = D.SectorSize);
  CLEAR(empty)
END FlatDir.
