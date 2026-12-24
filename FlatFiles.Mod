MODULE FlatFiles;
  IMPORT SDDrive, WatchDog, SYSTEM;
  CONST
    MaxName* = 31; MaxFileSize* = 7FFFFFFFH; MaxCache* = 8;
    OK* = 0; NotMounted* = 1; NotFound* = 2; Exists* = 3;
    BadName* = 4; Busy* = 5; NoSpace* = 6; BadArgument* = 7;
    EndOfFile* = 8; Corrupt* = 9; Closed* = 10; TooLarge* = 11;
    SuperMagic = 3153464FH; DirMagic = 31524944H;
    RootMagic = 31584449H; LeafMagic = 3146414CH;
    EntrySize = 64; Entries = (SDDrive.SectorSize - 8) DIV EntrySize;
    Pointers = (SDDrive.SectorSize - 8) DIV 4;
  TYPE
    Name* = ARRAY 32 OF CHAR;
    File* = POINTER TO FileDesc;
    FileDesc* = RECORD
      name*: Name;
      size*, modified*, pos*: INTEGER;
      head, dir, slot: INTEGER;
      open: BOOLEAN;
      next: File
    END;
    VolumeHeader = RECORD
      magic, version, sectorSize, capacity, freeHead, nextUnused, directory: INTEGER;
      reserved: ARRAY SDDrive.SectorSize - 28 OF BYTE
    END;
    VolumePtr = POINTER TO VolumeHeader;
    DirectoryEntry = RECORD
      name: Name;
      size, modified, head: INTEGER;
      reserved: ARRAY 20 OF BYTE
    END;
    DirectoryPage = RECORD
      magic, next: INTEGER;
      entries: ARRAY Entries OF DirectoryEntry;
      reserved: ARRAY SDDrive.SectorSize - 8 - Entries * EntrySize OF BYTE
    END;
    DirectoryPtr = POINTER TO DirectoryPage;
    SectorBuffer = RECORD bytes: SDDrive.Sector END;
    Cache = POINTER TO CacheDesc;
    CacheDesc = RECORD
      sector, kind: INTEGER;
      dirty: BOOLEAN;
      data: SectorBuffer
    END;
  VAR
    res*: INTEGER;
    mounted, headerDirty: BOOLEAN;
    capacity, nextUnused, freeHead, directory, cacheSize, victim: INTEGER;
    cache: ARRAY MaxCache OF Cache;
    opened, spare: File;
    emptyEntry: DirectoryEntry;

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

  PROCEDURE Configure(n: INTEGER);
    VAR i: INTEGER;
  BEGIN cacheSize := n; victim := 0;
    FOR i := 0 TO n - 1 DO
      IF cache[i] = NIL THEN NEW(cache[i]) END;
      cache[i].sector := -1; cache[i].kind := 0; cache[i].dirty := FALSE
    END
  END Configure;

  PROCEDURE VolumeView(c: INTEGER): VolumePtr;
  BEGIN RETURN SYSTEM.VAL(VolumePtr, SYSTEM.ADR(cache[c].data)) END VolumeView;

  PROCEDURE DirectoryView(c: INTEGER): DirectoryPtr;
  BEGIN RETURN SYSTEM.VAL(DirectoryPtr, SYSTEM.ADR(cache[c].data)) END DirectoryView;

  PROCEDURE Flush(c: INTEGER);
    VAR v: VolumePtr; d: DirectoryPtr;
  BEGIN
    IF cache[c].dirty THEN
      IF cache[c].kind = SuperMagic THEN
        v := VolumeView(c); SDDrive.PutSector(cache[c].sector, v^)
      ELSIF cache[c].kind = DirMagic THEN
        d := DirectoryView(c); SDDrive.PutSector(cache[c].sector, d^)
      ELSE SDDrive.PutSector(cache[c].sector, cache[c].data)
      END;
      cache[c].dirty := FALSE
    END
  END Flush;

  PROCEDURE Load(sector, kind: INTEGER): INTEGER;
    VAR i, found: INTEGER; v: VolumePtr; d: DirectoryPtr;
  BEGIN
    IF sector = 0 THEN kind := SuperMagic END;
    found := -1; i := 0;
    WHILE (i < cacheSize) & (found < 0) DO
      IF cache[i].sector = sector THEN found := i END;
      INC(i)
    END;
    IF found < 0 THEN
      found := victim; victim := (victim + 1) MOD cacheSize;
      Flush(found);
      IF kind = SuperMagic THEN v := VolumeView(found); SDDrive.GetSector(sector, v^)
      ELSIF kind = DirMagic THEN d := DirectoryView(found); SDDrive.GetSector(sector, d^)
      ELSE SDDrive.GetSector(sector, cache[found].data)
      END;
      cache[found].sector := sector; cache[found].dirty := FALSE;
      cache[found].kind := kind
    ELSIF kind # 0 THEN cache[found].kind := kind
    END
    RETURN found
  END Load;

  PROCEDURE Fetch(sector: INTEGER): INTEGER;
  BEGIN RETURN Load(sector, 0) END Fetch;

  PROCEDURE Word(sector, off: INTEGER): INTEGER;
    VAR i: INTEGER;
  BEGIN i := Fetch(sector)
    RETURN Get32(cache[i].data.bytes, off)
  END Word;

  PROCEDURE SetWord(sector, off, value: INTEGER);
    VAR i: INTEGER;
  BEGIN i := Fetch(sector); Put32(cache[i].data.bytes, off, value); cache[i].dirty := TRUE
  END SetWord;

  PROCEDURE Clear(sector: INTEGER);
    VAR i: INTEGER;
  BEGIN i := Fetch(sector); CLEAR(cache[i].data); cache[i].dirty := TRUE
  END Clear;

  PROCEDURE Valid(sector: INTEGER): BOOLEAN;
  BEGIN RETURN (sector >= 1) & (sector < nextUnused) END Valid;

  PROCEDURE CheckPage(sector, magic: INTEGER): BOOLEAN;
    VAR good: BOOLEAN; c: INTEGER; d: DirectoryPtr;
  BEGIN good := Valid(sector);
    IF good THEN
      IF magic = DirMagic THEN
        c := Load(sector, DirMagic); d := DirectoryView(c); good := d.magic = DirMagic
      ELSE good := Word(sector, 0) = magic
      END
    END;
    IF ~good THEN res := Corrupt END
    RETURN good
  END CheckPage;

  PROCEDURE Allocate(): INTEGER;
    VAR sector, next: INTEGER;
  BEGIN sector := 0;
    IF freeHead # 0 THEN
      IF (freeHead >= 2) & Valid(freeHead) THEN
        next := Word(freeHead, 0);
        IF (next = 0) OR ((next >= 2) & Valid(next) & (next # freeHead)) THEN
          sector := freeHead; freeHead := next
        ELSE res := Corrupt
        END
      ELSE res := Corrupt
      END
    ELSIF nextUnused < capacity THEN
      sector := nextUnused; INC(nextUnused)
    ELSE res := NoSpace
    END;
    IF sector # 0 THEN headerDirty := TRUE; Clear(sector) END
    RETURN sector
  END Allocate;

  PROCEDURE Free(sector: INTEGER);
  BEGIN SetWord(sector, 0, freeHead); freeHead := sector; headerDirty := TRUE END Free;

  PROCEDURE Sync*(): BOOLEAN;
    VAR i: INTEGER; v: VolumePtr;
  BEGIN res := OK;
    IF ~mounted THEN res := NotMounted
    ELSE
      IF headerDirty THEN
        i := Load(0, SuperMagic); v := VolumeView(i);
        v.magic := SuperMagic; v.version := 1; v.sectorSize := SDDrive.SectorSize;
        v.capacity := capacity; v.freeHead := freeHead;
        v.nextUnused := nextUnused; v.directory := directory;
        cache[i].dirty := TRUE; headerDirty := FALSE
      END;
      FOR i := 0 TO cacheSize - 1 DO Flush(i) END
    END
    RETURN res = OK
  END Sync;

  PROCEDURE Format*(sectors, cached: INTEGER): BOOLEAN;
    VAR good: BOOLEAN; c: INTEGER; d: DirectoryPtr;
  BEGIN res := OK; good := FALSE;
    IF opened # NIL THEN res := Busy
    ELSIF (sectors < 3) OR (cached < 1) OR (cached > MaxCache) THEN res := BadArgument
    ELSE
      Configure(cached); capacity := sectors; nextUnused := 2;
      freeHead := 0; directory := 1; mounted := TRUE; headerDirty := TRUE;
      Clear(0); Clear(1); c := Load(1, DirMagic); d := DirectoryView(c);
      d.magic := DirMagic; cache[c].dirty := TRUE; good := Sync()
    END
    RETURN good
  END Format;

  PROCEDURE Mount*(cached: INTEGER): BOOLEAN;
    VAR c: INTEGER; v: VolumePtr;
  BEGIN res := OK;
    IF mounted OR (opened # NIL) THEN res := Busy
    ELSIF (cached < 1) OR (cached > MaxCache) THEN res := BadArgument
    ELSE
      Configure(cached); c := Load(0, SuperMagic); v := VolumeView(c);
      IF (v.magic # SuperMagic) OR (v.version # 1) OR
          (v.sectorSize # SDDrive.SectorSize) THEN res := Corrupt
      ELSE
        capacity := v.capacity; freeHead := v.freeHead;
        nextUnused := v.nextUnused; directory := v.directory;
        IF (capacity < 3) OR (nextUnused < 2) OR (nextUnused > capacity) OR
            (directory # 1) THEN res := Corrupt
        ELSIF (freeHead # 0) & ((freeHead < 2) OR ~Valid(freeHead)) THEN res := Corrupt
        ELSIF CheckPage(directory, DirMagic) THEN mounted := TRUE; headerDirty := FALSE
        END
      END
    END
    RETURN res = OK
  END Mount;

  PROCEDURE Unmount*(): BOOLEAN;
    VAR good: BOOLEAN;
  BEGIN good := FALSE; res := OK;
    IF opened # NIL THEN res := Busy
    ELSE good := Sync(); IF good THEN mounted := FALSE END
    END
    RETURN good
  END Unmount;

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
    VAR page, steps, i, c: INTEGER; found, same: BOOLEAN; d: DirectoryPtr;
  BEGIN page := directory; steps := 0; found := FALSE;
    WHILE (page # 0) & ~found & (res = OK) DO
      INC(steps);
      IF (steps >= capacity) OR ~CheckPage(page, DirMagic) THEN res := Corrupt
      ELSE
        c := Load(page, DirMagic); d := DirectoryView(c); slot := 0;
        WHILE (slot < Entries) & ~found DO
          i := 0; same := TRUE;
          WHILE (i < 32) & same DO
            IF i < LEN(name) THEN same := d.entries[slot].name[i] = name[i]
            ELSE same := d.entries[slot].name[i] = 0X
            END;
            IF same & (d.entries[slot].name[i] = 0X) THEN i := 32 ELSE INC(i) END
          END;
          IF same THEN found := TRUE; sector := page ELSE INC(slot) END
        END;
        IF ~found THEN page := d.next END
      END
    END;
    IF ~found & (res = OK) THEN res := NotFound END
    RETURN found
  END Find;

  PROCEDURE EmptySlot(VAR sector, slot: INTEGER): BOOLEAN;
    VAR page, last, steps, c: INTEGER; found: BOOLEAN; d: DirectoryPtr;
  BEGIN page := directory; last := 0; steps := 0; found := FALSE;
    WHILE (page # 0) & ~found & (res = OK) DO
      INC(steps);
      IF (steps >= capacity) OR ~CheckPage(page, DirMagic) THEN res := Corrupt
      ELSE
        c := Load(page, DirMagic); d := DirectoryView(c); slot := 0;
        WHILE (slot < Entries) & ~found DO
          IF d.entries[slot].name[0] = 0X THEN found := TRUE; sector := page ELSE INC(slot) END
        END;
        last := page;
        IF ~found THEN page := d.next END
      END
    END;
    IF ~found & (res = OK) THEN
      page := Allocate();
      IF page # 0 THEN
        c := Load(page, DirMagic); d := DirectoryView(c);
        d.magic := DirMagic; cache[c].dirty := TRUE;
        c := Load(last, DirMagic); d := DirectoryView(c);
        d.next := page; cache[c].dirty := TRUE;
        sector := page; slot := 0; found := TRUE
      END
    END
    RETURN found
  END EmptySlot;

  PROCEDURE InUse(sector, slot: INTEGER): BOOLEAN;
    VAR f: File;
  BEGIN f := opened;
    WHILE (f # NIL) & ((f.dir # sector) OR (f.slot # slot)) DO f := f.next END
    RETURN f # NIL
  END InUse;

  PROCEDURE Handle(name: ARRAY OF CHAR; sector, slot: INTEGER): File;
    VAR f: File; i, c: INTEGER; d: DirectoryPtr;
  BEGIN
    IF spare = NIL THEN NEW(f) ELSE f := spare; spare := f.next END;
    i := 0;
    WHILE (i < MaxName) & (i < LEN(name)) & (name[i] # 0X) DO
      f.name[i] := name[i]; INC(i)
    END;
    f.name[i] := 0X; f.dir := sector; f.slot := slot; f.pos := 0;
    c := Load(sector, DirMagic); d := DirectoryView(c);
    f.size := d.entries[slot].size; f.modified := d.entries[slot].modified;
    f.head := d.entries[slot].head; f.open := TRUE;
    f.next := opened; opened := f
    RETURN f
  END Handle;

  PROCEDURE Update(f: File);
    VAR c: INTEGER; d: DirectoryPtr;
  BEGIN c := Load(f.dir, DirMagic); d := DirectoryView(c);
    d.entries[f.slot].size := f.size;
    d.entries[f.slot].modified := f.modified;
    d.entries[f.slot].head := f.head; cache[c].dirty := TRUE
  END Update;

  PROCEDURE Create*(name: ARRAY OF CHAR): File;
    VAR sector, slot, c, i: INTEGER; f: File; d: DirectoryPtr;
  BEGIN res := OK; f := NIL;
    IF ~mounted THEN res := NotMounted
    ELSIF ~NameOK(name) THEN res := BadName
    ELSIF Find(name, sector, slot) THEN res := Exists
    ELSIF res = NotFound THEN
      res := OK;
      IF EmptySlot(sector, slot) THEN
        c := Load(sector, DirMagic); d := DirectoryView(c);
        d.entries[slot] := emptyEntry; i := 0;
        WHILE (i < MaxName) & (i < LEN(name)) & (name[i] # 0X) DO
          d.entries[slot].name[i] := name[i]; INC(i)
        END;
        d.entries[slot].modified := WatchDog.Seconds; cache[c].dirty := TRUE;
        f := Handle(name, sector, slot)
      END
    END
    RETURN f
  END Create;

  PROCEDURE Open*(name: ARRAY OF CHAR): File;
    VAR sector, slot, size, head, c: INTEGER; f: File; d: DirectoryPtr;
  BEGIN res := OK; f := NIL;
    IF ~mounted THEN res := NotMounted
    ELSIF ~NameOK(name) THEN res := BadName
    ELSIF Find(name, sector, slot) THEN
      IF InUse(sector, slot) THEN res := Busy
      ELSE
        c := Load(sector, DirMagic); d := DirectoryView(c);
        size := d.entries[slot].size; head := d.entries[slot].head;
        IF (size < 0) OR ((head = 0) & (size > 0)) THEN res := Corrupt
        ELSIF (head # 0) & ~CheckPage(head, RootMagic) THEN res := Corrupt
        ELSE f := Handle(name, sector, slot)
        END
      END
    END
    RETURN f
  END Open;

  PROCEDURE Close*(VAR f: File);
    VAR p, q: File; good: BOOLEAN;
  BEGIN res := OK;
    IF (f = NIL) OR ~f.open THEN res := Closed
    ELSE
      good := Sync();
      IF good THEN
        p := NIL; q := opened;
        WHILE (q # NIL) & (q # f) DO p := q; q := q.next END;
        IF q = NIL THEN res := Closed
        ELSE
          IF p = NIL THEN opened := f.next ELSE p.next := f.next END;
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
      root := Allocate();
      IF root # 0 THEN SetWord(root, 0, RootMagic); f.head := root; Update(f) END
    END;
    WHILE (root # 0) & (steps > 0) & (res = OK) DO
      IF CheckPage(root, RootMagic) THEN
        page := Word(root, 4);
        IF (page = 0) & grow THEN
          page := Allocate();
          IF page # 0 THEN SetWord(page, 0, RootMagic); SetWord(root, 4, page) END
        END;
        previous := root; root := page; DEC(steps)
      END
    END;
    data := 0;
    IF (root # 0) & (res = OK) THEN
      IF CheckPage(root, RootMagic) THEN
        slot := (number DIV Pointers) MOD Pointers;
        leaf := Word(root, 8 + slot * 4);
        IF (leaf = 0) & grow THEN
          previousLeaf := 0;
          IF slot > 0 THEN previousLeaf := Word(root, 8 + (slot - 1) * 4)
          ELSIF previous # 0 THEN previousLeaf := Word(previous, 8 + (Pointers - 1) * 4)
          END;
          IF number >= Pointers THEN
            IF (previousLeaf = 0) OR ~CheckPage(previousLeaf, LeafMagic) THEN res := Corrupt
            ELSIF Word(previousLeaf, 4) # 0 THEN res := Corrupt
            END
          END;
          IF res = OK THEN
            leaf := Allocate();
            IF leaf # 0 THEN
              SetWord(leaf, 0, LeafMagic);
              IF previousLeaf # 0 THEN SetWord(previousLeaf, 4, leaf) END;
              SetWord(root, 8 + slot * 4, leaf)
            END
          END
        END;
        IF (leaf # 0) & (res = OK) THEN
          IF CheckPage(leaf, LeafMagic) THEN
            slot := number MOD Pointers; data := Word(leaf, 8 + slot * 4);
            IF (data = 0) & grow THEN
              data := Allocate(); IF data # 0 THEN SetWord(leaf, 8 + slot * 4, data) END
            END;
            IF (data # 0) & ((data < 2) OR ~Valid(data)) THEN data := 0; res := Corrupt END
          END
        END
      END
    END;
    IF (data = 0) & (res = OK) THEN res := Corrupt END
    RETURN data
  END DataSector;

  PROCEDURE Ready(f: File): BOOLEAN;
  BEGIN res := OK;
    IF ~mounted THEN res := NotMounted
    ELSIF (f = NIL) OR ~f.open THEN res := Closed
    END
    RETURN res = OK
  END Ready;

  PROCEDURE Seek*(f: File; position: INTEGER): BOOLEAN;
    VAR sector: INTEGER;
  BEGIN
    IF Ready(f) THEN
      IF (position < 0) OR (position > f.size) THEN res := BadArgument
      ELSE
        IF position < f.size THEN sector := DataSector(f, position DIV SDDrive.SectorSize, FALSE)
        ELSIF position > 0 THEN sector := DataSector(f, (position - 1) DIV SDDrive.SectorSize, FALSE)
        END;
        IF res = OK THEN f.pos := position END
      END
    END
    RETURN res = OK
  END Seek;

  PROCEDURE Read*(f: File; VAR data: ARRAY OF BYTE; count: INTEGER): INTEGER;
    VAR done, n, sector, c, off, chunk, i: INTEGER;
  BEGIN done := 0;
    IF Ready(f) THEN
      IF (count < 0) OR (count > LEN(data)) THEN res := BadArgument
      ELSE
        n := count; IF n > f.size - f.pos THEN n := f.size - f.pos END;
        WHILE (done < n) & (res = OK) DO
          sector := DataSector(f, f.pos DIV SDDrive.SectorSize, FALSE);
          IF sector # 0 THEN
            c := Fetch(sector); off := f.pos MOD SDDrive.SectorSize;
            chunk := SDDrive.SectorSize - off; IF chunk > n - done THEN chunk := n - done END;
            FOR i := 0 TO chunk - 1 DO data[done + i] := cache[c].data.bytes[off + i] END;
            INC(done, chunk); INC(f.pos, chunk)
          END
        END;
        IF (done < count) & (res = OK) THEN res := EndOfFile END
      END
    END
    RETURN done
  END Read;

  PROCEDURE Write*(f: File; data: ARRAY OF BYTE; count: INTEGER): INTEGER;
    VAR done, n, sector, c, off, chunk, i: INTEGER;
  BEGIN done := 0;
    IF Ready(f) THEN
      IF (count < 0) OR (count > LEN(data)) THEN res := BadArgument
      ELSE
        n := count; IF n > MaxFileSize - f.pos THEN n := MaxFileSize - f.pos END;
        WHILE (done < n) & (res = OK) DO
          sector := DataSector(f, f.pos DIV SDDrive.SectorSize, TRUE);
          IF sector # 0 THEN
            c := Fetch(sector); off := f.pos MOD SDDrive.SectorSize;
            chunk := SDDrive.SectorSize - off; IF chunk > n - done THEN chunk := n - done END;
            FOR i := 0 TO chunk - 1 DO cache[c].data.bytes[off + i] := data[done + i] END;
            cache[c].dirty := TRUE; INC(done, chunk); INC(f.pos, chunk);
            IF f.pos > f.size THEN f.size := f.pos END
          END
        END;
        IF done > 0 THEN f.modified := WatchDog.Seconds; Update(f) END;
        IF (done < count) & (res = OK) THEN res := TooLarge END
      END
    END
    RETURN done
  END Write;

  PROCEDURE Delete*(name: ARRAY OF CHAR): BOOLEAN;
    VAR sector, slot, root, nextRoot, leaf, data, i, j, steps, c: INTEGER;
      d: DirectoryPtr;
  BEGIN res := OK;
    IF ~mounted THEN res := NotMounted
    ELSIF ~NameOK(name) THEN res := BadName
    ELSIF Find(name, sector, slot) THEN
      IF InUse(sector, slot) THEN res := Busy
      ELSE
        c := Load(sector, DirMagic); d := DirectoryView(c);
        root := d.entries[slot].head; steps := 0;
        WHILE (root # 0) & (res = OK) DO
          INC(steps);
          IF (steps >= capacity) OR ~CheckPage(root, RootMagic) THEN res := Corrupt
          ELSE
            nextRoot := Word(root, 4); i := 0;
            WHILE (i < Pointers) & (res = OK) DO
              leaf := Word(root, 8 + i * 4);
              IF leaf # 0 THEN
                IF CheckPage(leaf, LeafMagic) THEN
                  j := 0;
                  WHILE (j < Pointers) & (res = OK) DO
                    data := Word(leaf, 8 + j * 4);
                    IF data # 0 THEN
                      IF (data >= 2) & Valid(data) THEN Free(data) ELSE res := Corrupt END
                    END;
                    INC(j)
                  END;
                  IF res = OK THEN Free(leaf) END
                END
              END;
              INC(i)
            END;
            IF res = OK THEN Free(root); root := nextRoot END
          END
        END;
        IF res = OK THEN
          c := Load(sector, DirMagic); d := DirectoryView(c);
          d.entries[slot] := emptyEntry; cache[c].dirty := TRUE
        END
      END
    END
    RETURN res = OK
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
      IF f.size - f.pos < 4 THEN res := EndOfFile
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
      IF b > 1 THEN res := Corrupt; good := FALSE ELSE value := b = 1 END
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

BEGIN
  ASSERT(SYSTEM.SIZE(INTEGER) = 4);
  ASSERT(SYSTEM.SIZE(VolumeHeader) = SDDrive.SectorSize);
  ASSERT(SYSTEM.SIZE(DirectoryEntry) = EntrySize);
  ASSERT(SYSTEM.SIZE(DirectoryPage) = SDDrive.SectorSize);
  ASSERT(SYSTEM.SIZE(SectorBuffer) = SDDrive.SectorSize);
  CLEAR(emptyEntry);
  res := OK; mounted := FALSE; headerDirty := FALSE;
  opened := NIL; spare := NIL; cacheSize := 0;
  cache[0] := NIL; cache[1] := NIL; cache[2] := NIL; cache[3] := NIL;
  cache[4] := NIL; cache[5] := NIL; cache[6] := NIL; cache[7] := NIL
END FlatFiles.
