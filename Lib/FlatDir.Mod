MODULE FlatDir;
  IMPORT D := FlatDrive, FilePrefix, WatchDog;
  CONST NameSize* = 20; MaxName* = NameSize - 1; MaxFileSize* = 7FFFFFFFH;
    RootMagic = 31584449H; LeafMagic = 3146414CH;
    RootPointers = (D.SectorSize - 12) DIV 4;
    LeafPointers = (D.SectorSize - 8) DIV 4;
    (*Flat v3 disk layout. The compiler's RECORD layout is independent of it.*)
    Next = 4; Previous = 8; RootLinks = 12; LeafLinks = 8;
    EntrySize = NameSize + 12; Entries = (D.SectorSize - 8) DIV EntrySize;
  TYPE
    Name* = ARRAY NameSize OF CHAR;
    DirectoryEntry = RECORD
      name: Name;
      size, modified, head: INTEGER
    END;
    Checkpoint* = PROCEDURE;
    File* = RECORD
      name*: Name;
      size*, modified*, head*, pos*: INTEGER;
      sector*, slot*: INTEGER;
      root, rootIndex, leaf, leafIndex: INTEGER;
      open*: BOOLEAN
    END;
  VAR empty: ARRAY EntrySize OF BYTE;

  PROCEDURE EntryOffset(slot: INTEGER): INTEGER;
  BEGIN ASSERT((slot >= 0) & (slot < Entries))
    RETURN 8 + slot * EntrySize
  END EntryOffset;

  PROCEDURE ReadEntry(sector, slot: INTEGER; VAR entry: DirectoryEntry);
    VAR raw: ARRAY EntrySize OF BYTE; i: INTEGER;
  BEGIN
    D.ReadBytes(sector, EntryOffset(slot), raw, 0, EntrySize);
    FOR i := 0 TO NameSize - 1 DO entry.name[i] := CHR(raw[i]) END;
    entry.size := D.Get32(raw, NameSize);
    entry.modified := D.Get32(raw, NameSize + 4);
    entry.head := D.Get32(raw, NameSize + 8)
  END ReadEntry;

  PROCEDURE WriteEntry(sector, slot: INTEGER; name: ARRAY OF CHAR; size, modified, head: INTEGER);
    VAR raw: ARRAY EntrySize OF BYTE; i: INTEGER;
  BEGIN
    i := 0; CLEAR(raw);
    WHILE (i < MaxName) & (name[i] # 0X) DO raw[i] := ORD(name[i]); INC(i) END;
    D.Put32(raw, NameSize, size); D.Put32(raw, NameSize + 4, modified);
    D.Put32(raw, NameSize + 8, head);
    D.WriteBytes(sector, EntryOffset(slot), raw, 0, EntrySize)
  END WriteEntry;

  PROCEDURE WriteMetadata(sector, slot, size, modified, head: INTEGER);
    VAR raw: ARRAY 12 OF BYTE;
  BEGIN
    D.Put32(raw, 0, size); D.Put32(raw, 4, modified); D.Put32(raw, 8, head);
    D.WriteBytes(sector, EntryOffset(slot) + NameSize, raw, 0, LEN(raw))
  END WriteMetadata;

  PROCEDURE CheckRoot(sector: INTEGER): BOOLEAN;
    VAR good: BOOLEAN;
  BEGIN good := (sector >= 2) & D.Valid(sector);
    IF good THEN good := D.Word(sector, 0) = RootMagic END;
    IF ~good THEN D.SetResult(D.Corrupt) END
    RETURN good
  END CheckRoot;

  PROCEDURE CheckLeaf(sector: INTEGER): BOOLEAN;
    VAR good: BOOLEAN;
  BEGIN good := (sector >= 2) & D.Valid(sector);
    IF good THEN good := D.Word(sector, 0) = LeafMagic END;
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

  PROCEDURE FindExact*(name: ARRAY OF CHAR; VAR sector, slot: INTEGER): BOOLEAN;
    VAR at, steps, i: INTEGER; found, same: BOOLEAN; raw: ARRAY NameSize OF BYTE;
  BEGIN at := D.directory; steps := 0; found := FALSE;
    WHILE (at # 0) & ~found & (D.res = D.OK) DO
      INC(steps);
      IF (steps >= D.capacity) OR ~D.CheckPage(at, D.DirectoryMagic) THEN D.SetResult(D.Corrupt)
      ELSE
        slot := 0;
        WHILE (slot < Entries) & ~found DO
          D.ReadBytes(at, EntryOffset(slot), raw, 0, NameSize);
          i := 0; same := TRUE;
          WHILE (i < NameSize) & same DO
            same := raw[i] = ORD(name[i]);
            IF same & (raw[i] = 0) THEN i := NameSize ELSE INC(i) END
          END;
          IF same THEN found := TRUE; sector := at ELSE INC(slot) END
        END;
        IF ~found THEN at := D.Word(at, Next) END
      END
    END;
    IF ~found & (D.res = D.OK) THEN D.SetResult(D.NotFound) END
    RETURN found
  END FindExact;

  PROCEDURE EmptySlot*(VAR sector, slot: INTEGER): BOOLEAN;
    VAR at, last, steps: INTEGER; found: BOOLEAN; raw: ARRAY 1 OF BYTE;
  BEGIN at := D.directory; last := 0; steps := 0; found := FALSE;
    WHILE (at # 0) & ~found & (D.res = D.OK) DO
      INC(steps);
      IF (steps >= D.capacity) OR ~D.CheckPage(at, D.DirectoryMagic) THEN D.SetResult(D.Corrupt)
      ELSE
        slot := 0;
        WHILE (slot < Entries) & ~found DO
          D.ReadBytes(at, EntryOffset(slot), raw, 0, 1);
          IF raw[0] = 0 THEN found := TRUE; sector := at ELSE INC(slot) END
        END;
        last := at;
        IF ~found THEN at := D.Word(at, Next) END
      END
    END;
    IF ~found & (D.res = D.OK) THEN
      at := D.Allocate();
      IF at # 0 THEN
        D.SetWord(at, 0, D.DirectoryMagic); D.SetWord(last, Next, at);
        sector := at; slot := 0; found := TRUE
      END
    END
    RETURN found
  END EmptySlot;

  PROCEDURE Init*(VAR f: File);
    (*Call before first use; never reinitialize an open file.*)
  BEGIN CLEAR(f); f.sector := -1; f.slot := -1 END Init;

  PROCEDURE LoadFile(VAR f: File; sector, slot: INTEGER);
    VAR entry: DirectoryEntry;
  BEGIN ReadEntry(sector, slot, entry);
    f.name := entry.name; f.size := entry.size; f.modified := entry.modified; f.head := entry.head;
    f.pos := 0; f.sector := sector; f.slot := slot;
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

  PROCEDURE CloseReader*(VAR f: File);
  BEGIN f.open := FALSE; D.Release END CloseReader;

  PROCEDURE Ready(VAR f: File): BOOLEAN;
  BEGIN D.SetResult(D.OK)
    RETURN Valid(f)
  END Ready;

  PROCEDURE Create*(VAR f: File; name: ARRAY OF CHAR);
    VAR sector, slot: INTEGER;
  BEGIN D.SetResult(D.OK);
    IF ~D.mounted THEN D.SetResult(D.NotMounted)
    ELSIF f.open THEN D.SetResult(D.Busy)
    ELSIF ~NameOK(name) THEN D.SetResult(D.BadName)
    ELSIF FindExact(name, sector, slot) THEN D.SetResult(D.Exists)
    ELSIF D.res = D.NotFound THEN
      D.SetResult(D.OK);
      IF EmptySlot(sector, slot) THEN
        WriteEntry(sector, slot, name, 0, WatchDog.Seconds, 0);
        LoadFile(f, sector, slot)
      END
    END
  END Create;

  PROCEDURE OpenStaged*(VAR f: File; name: Name);
    (*The wrapper supplies a validated name or an empty scratch name.*)
  BEGIN
    Init(f); f.name := name; f.modified := WatchDog.Seconds;
    f.open := TRUE; D.Retain
  END OpenStaged;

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
          found := FindExact(full, sector, slot);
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
          ((D.res = D.OK) & FindExact(name, sector, slot)) THEN
      LoadFile(f, sector, slot);
      IF (f.size < 0) OR ((f.head = 0) & (f.size > 0)) THEN D.SetResult(D.Corrupt)
      ELSIF (f.head # 0) & ~CheckRoot(f.head) THEN D.SetResult(D.Corrupt) END;
      IF D.res # D.OK THEN CloseReader(f) END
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
  BEGIN
    IF Valid(e) THEN
      IF (size < 0) OR (head < 0) OR ((size > 0) & (head = 0)) THEN D.SetResult(D.BadArgument)
      ELSIF (head # 0) & ((head < 2) OR ~D.Valid(head)) THEN D.SetResult(D.BadArgument)
      ELSE
        IF e.sector >= 0 THEN
          WriteMetadata(e.sector, e.slot, size, modified, head)
        END;
        IF e.head # head THEN ResetIndex(e) END;
        e.size := size; e.modified := modified; e.head := head
      END
    END
  END Update;

  PROCEDURE Remove*(VAR e: File);
  BEGIN D.SetResult(D.OK);
    IF Valid(e) THEN
      IF (e.sector < 0) OR (e.head # 0) OR (e.size # 0) THEN D.SetResult(D.BadArgument)
      ELSE D.WriteBytes(e.sector, EntryOffset(e.slot), empty, 0, EntrySize); CloseReader(e)
      END
    END
  END Remove;
  PROCEDURE Close*(VAR f: File);
  BEGIN IF Ready(f) THEN D.Sync(); IF D.res = D.OK THEN CloseReader(f) END END
  END Close;

  PROCEDURE DataSector(VAR f: File; number: INTEGER; grow: BOOLEAN): INTEGER;
    VAR root, index, target, page, previous, leaf, previousLeaf, slot, data: INTEGER;
  BEGIN
    (*Cache sector numbers so this state survives eviction.*)
    target := number DIV LeafPointers DIV RootPointers;
    root := f.root; index := f.rootIndex; data := 0;
    IF root = 0 THEN root := f.head; index := 0 END;
    IF (root = 0) & grow THEN
      root := D.Allocate();
      IF root # 0 THEN
        D.SetWord(root, 0, RootMagic);
        Update(f, f.size, f.modified, root)
      END
    END;
    WHILE (root # 0) & (index # target) & (D.res = D.OK) DO
      IF CheckRoot(root) THEN
        IF index < target THEN
          page := D.Word(root, Next);
          IF (page = 0) & grow THEN
            page := D.Allocate();
            IF page # 0 THEN
              D.SetWord(page, 0, RootMagic); D.SetWord(page, Previous, root);
              D.SetWord(root, Next, page)
            END
          END;
          IF (page # 0) & (D.res = D.OK) THEN
            IF CheckRoot(page) THEN
              IF D.Word(page, Previous) # root THEN D.SetResult(D.Corrupt) END
            END
          END;
          INC(index)
        ELSE
          page := D.Word(root, Previous);
          IF page # 0 THEN
            IF CheckRoot(page) THEN
              IF D.Word(page, Next) # root THEN D.SetResult(D.Corrupt) END
            END
          END;
          DEC(index)
        END;
        root := page
      END
    END;
    IF (root # 0) & (D.res = D.OK) THEN
      IF CheckRoot(root) THEN
        IF (index = 0) & ((root # f.head) OR (D.Word(root, Previous) # 0)) THEN D.SetResult(D.Corrupt)
        ELSE
          f.root := root; f.rootIndex := index;
          index := number DIV LeafPointers;
          IF (f.leaf # 0) & (f.leafIndex = index) THEN leaf := f.leaf
          ELSE
            slot := index MOD RootPointers; leaf := D.Word(root, RootLinks + 4 * slot);
            IF (leaf = 0) & grow THEN
              previousLeaf := 0; previous := D.Word(root, Previous);
              IF slot > 0 THEN previousLeaf := D.Word(root, RootLinks + 4 * (slot - 1))
              ELSIF previous # 0 THEN
                IF CheckRoot(previous) THEN
                  previousLeaf := D.Word(previous, RootLinks + 4 * (RootPointers - 1))
                END
              END;
              IF number >= LeafPointers THEN
                IF CheckLeaf(previousLeaf) THEN
                  IF D.Word(previousLeaf, Next) # 0 THEN D.SetResult(D.Corrupt) END
                END
              END;
              IF D.res = D.OK THEN
                leaf := D.Allocate();
                IF leaf # 0 THEN
                  D.SetWord(leaf, 0, LeafMagic);
                  IF previousLeaf # 0 THEN D.SetWord(previousLeaf, Next, leaf) END;
                  D.SetWord(root, RootLinks + 4 * slot, leaf)
                END
              END
            END
          END;
          IF (leaf # 0) & (D.res = D.OK) THEN
            IF CheckLeaf(leaf) THEN
              f.leaf := leaf; f.leafIndex := index;
              slot := number MOD LeafPointers; data := D.Word(leaf, LeafLinks + 4 * slot);
              IF (data = 0) & grow THEN
                data := D.Allocate();
                IF data # 0 THEN D.SetWord(leaf, LeafLinks + 4 * slot, data) END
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

  PROCEDURE ReadAt*(VAR f: File; position: INTEGER; VAR data: ARRAY OF BYTE; count: INTEGER): INTEGER;
    VAR done, n, sector, off, chunk: INTEGER;
  BEGIN done := 0;
    IF Ready(f) THEN
      IF (position < 0) OR (position > f.size) OR (count < 0) OR (count > LEN(data)) THEN
        D.SetResult(D.BadArgument)
      ELSE
        n := count; IF n > f.size - position THEN n := f.size - position END;
        WHILE (done < n) & (D.res = D.OK) DO
          sector := DataSector(f, position DIV D.SectorSize, FALSE);
          IF sector # 0 THEN
            off := position MOD D.SectorSize;
            chunk := D.SectorSize - off; IF chunk > n - done THEN chunk := n - done END;
            D.ReadBytes(sector, off, data, done, chunk);
            INC(done, chunk); INC(position, chunk)
          END
        END;
        IF (done < count) & (D.res = D.OK) THEN D.SetResult(D.EndOfFile) END
      END
    END
    RETURN done
  END ReadAt;

  PROCEDURE Read*(VAR f: File; VAR data: ARRAY OF BYTE; count: INTEGER): INTEGER;
    VAR done: INTEGER;
  BEGIN
    done := ReadAt(f, f.pos, data, count); INC(f.pos, done)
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

  PROCEDURE FreeChain*(root: INTEGER; checkpoint: Checkpoint);
    VAR nextRoot, previous, leaf, data, i, j, steps: INTEGER;
  BEGIN previous := 0; steps := 0;
    WHILE (root # 0) & (D.res = D.OK) DO
      INC(steps);
      IF (steps >= D.capacity) OR ~CheckRoot(root) THEN D.SetResult(D.Corrupt)
      ELSE
        nextRoot := D.Word(root, Next); i := 0;
        IF D.Word(root, Previous) # previous THEN D.SetResult(D.Corrupt) END;
        WHILE (i < RootPointers) & (D.res = D.OK) DO
          leaf := D.Word(root, RootLinks + 4 * i);
          IF leaf # 0 THEN
            IF CheckLeaf(leaf) THEN
              j := 0;
              WHILE (j < LeafPointers) & (D.res = D.OK) DO
                data := D.Word(leaf, LeafLinks + 4 * j);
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

  PROCEDURE EntryHead*(sector, slot: INTEGER): INTEGER;
  BEGIN RETURN D.Word(sector, EntryOffset(slot) + NameSize + 8)
  END EntryHead;

  PROCEDURE BindName*(VAR f: File; name: Name; sector, slot: INTEGER);
    (*The wrapper has resolved the target slot and flushed staged data.*)
  BEGIN
    IF (f.sector >= 0) & ((f.sector # sector) OR (f.slot # slot)) THEN
      D.WriteBytes(f.sector, EntryOffset(f.slot), empty, 0, EntrySize)
    END;
    f.name := name; f.sector := sector; f.slot := slot;
    WriteEntry(sector, slot, name, f.size, f.modified, f.head)
  END BindName;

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
      IF e.open THEN CloseReader(e) END;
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


  PROCEDURE SameFile*(a, b: File): BOOLEAN;
  BEGIN RETURN a.open & b.open &
    (((a.sector >= 0) & (a.sector = b.sector) & (a.slot = b.slot)) OR
      ((a.head # 0) & (a.head = b.head)))
  END SameFile;
  
  PROCEDURE Truncate*(VAR f: File);
    VAR retired: INTEGER;
  BEGIN
    retired := f.head; Update(f, 0, WatchDog.Seconds, 0);
    IF D.res = D.OK THEN Seek(f, 0) END;
    IF (D.res = D.OK) & (retired # 0) THEN
      IF f.sector >= 0 THEN D.Sync() END;
      IF D.res = D.OK THEN FreeChain(retired, NIL) END
    END;
    IF D.res = D.OK THEN D.Sync() END
  END Truncate;

  PROCEDURE Publish*(VAR f: File; name: Name): BOOLEAN;
    VAR sector, slot, retired: INTEGER;
      found, installed: BOOLEAN;
  BEGIN
    installed := FALSE; retired := 0;
    found := FindExact(name, sector, slot);
    IF found THEN retired := EntryHead(sector, slot)
    ELSIF D.res = D.NotFound THEN
      D.SetResult(D.OK);
      IF f.sector >= 0 THEN sector := f.sector; slot := f.slot; found := TRUE
      ELSE found := EmptySlot(sector, slot)
      END
    END;
    IF found THEN D.Sync() END;
    IF found & (D.res = D.OK) THEN
      IF (sector = f.sector) & (slot = f.slot) THEN retired := 0 END;
      BindName(f, name, sector, slot);
      D.Sync(); installed := TRUE;
      IF (retired # 0) & (D.res = D.OK) THEN
        FreeChain(retired, NIL);
        IF D.res = D.OK THEN D.Sync() END
      END
    END
    RETURN installed
  END Publish;


BEGIN
  CLEAR(empty)
END FlatDir.
