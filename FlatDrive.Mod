MODULE FlatDrive;
  IMPORT SDDrive, SYSTEM;
  CONST
    SectorSize* = SDDrive.SectorSize; MaxCache* = 8;
    OK* = 0; NotMounted* = 1; NotFound* = 2; Exists* = 3;
    BadName* = 4; Busy* = 5; NoSpace* = 6; BadArgument* = 7;
    EndOfFile* = 8; Corrupt* = 9; Closed* = 10; TooLarge* = 11;
    DirectoryMagic* = 31524944H; SuperMagic = 3153464FH;
  TYPE
    VolumeHeader = RECORD
      magic, version, sectorSize, capacity, freeHead, nextUnused, directory: INTEGER;
      reserved: ARRAY SectorSize - 28 OF BYTE
    END;
    VolumePtr = POINTER TO VolumeHeader;
    PageHeader = RECORD magic, next: INTEGER; reserved: ARRAY SectorSize - 8 OF BYTE END;
    PagePtr = POINTER TO PageHeader;
    SectorBuffer = RECORD bytes: SDDrive.Sector END;
    Cache = POINTER TO CacheDesc;
    CacheDesc = RECORD sector: INTEGER; dirty: BOOLEAN; data: SectorBuffer END;
  VAR
    res*: INTEGER;
    mounted, headerDirty: BOOLEAN;
    capacity, nextUnused, freeHead, directory, cacheSize, victim, users: INTEGER;
    cache: ARRAY MaxCache OF Cache;

  PROCEDURE SetResult*(code: INTEGER);
  BEGIN res := code END SetResult;

  PROCEDURE IsMounted*(): BOOLEAN;
  BEGIN RETURN mounted END IsMounted;

  PROCEDURE Capacity*(): INTEGER;
  BEGIN RETURN capacity END Capacity;

  PROCEDURE DirectoryHead*(): INTEGER;
  BEGIN RETURN directory END DirectoryHead;

  PROCEDURE Retain*;
  BEGIN ASSERT(mounted); INC(users) END Retain;

  PROCEDURE Release*;
  BEGIN ASSERT(users > 0); DEC(users) END Release;

  PROCEDURE Get32(data: ARRAY OF BYTE; off: INTEGER): INTEGER;
    VAR hi, value: INTEGER;
  BEGIN hi := data[off + 3]; value := data[off];
    IF hi >= 128 THEN DEC(hi, 256) END
    RETURN value + data[off + 1] * 256 + data[off + 2] * 65536 + hi * 1000000H
  END Get32;

  PROCEDURE Put32(VAR data: ARRAY OF BYTE; off, value: INTEGER);
    VAR i: INTEGER;
  BEGIN FOR i := 0 TO 3 DO data[off + i] := value MOD 256; value := value DIV 256 END
  END Put32;

  PROCEDURE Configure(n: INTEGER);
    VAR i: INTEGER;
  BEGIN cacheSize := n; victim := 0;
    FOR i := 0 TO n - 1 DO
      IF cache[i] = NIL THEN NEW(cache[i]) END;
      cache[i].sector := -1; cache[i].dirty := FALSE
    END
  END Configure;

  PROCEDURE VolumeView(c: INTEGER): VolumePtr;
  BEGIN RETURN SYSTEM.VAL(VolumePtr, SYSTEM.ADR(cache[c].data)) END VolumeView;

  PROCEDURE Flush(c: INTEGER);
    VAR v: VolumePtr;
  BEGIN
    IF cache[c].dirty THEN
      IF cache[c].sector = 0 THEN
        v := VolumeView(c); SDDrive.PutSector(0, v^)
      ELSE SDDrive.PutSector(cache[c].sector, cache[c].data)
      END;
      cache[c].dirty := FALSE
    END
  END Flush;

  PROCEDURE Fetch(sector: INTEGER): INTEGER;
    VAR i, found: INTEGER; v: VolumePtr;
  BEGIN found := -1; i := 0;
    WHILE (i < cacheSize) & (found < 0) DO
      IF cache[i].sector = sector THEN found := i END;
      INC(i)
    END;
    IF found < 0 THEN
      found := victim; victim := (victim + 1) MOD cacheSize; Flush(found);
      IF sector = 0 THEN v := VolumeView(found); SDDrive.GetSector(0, v^)
      ELSE SDDrive.GetSector(sector, cache[found].data)
      END;
      cache[found].sector := sector; cache[found].dirty := FALSE
    END
    RETURN found
  END Fetch;

  PROCEDURE Address*(sector: INTEGER): INTEGER;
    (*View valid only until the next cache fetch. No sector copy is made.*)
    VAR c: INTEGER;
  BEGIN c := Fetch(sector)
    RETURN SYSTEM.ADR(cache[c].data)
  END Address;

  PROCEDURE Dirty*(sector: INTEGER);
    VAR c: INTEGER;
  BEGIN c := Fetch(sector); cache[c].dirty := TRUE END Dirty;

  PROCEDURE Word*(sector, off: INTEGER): INTEGER;
    VAR c: INTEGER;
  BEGIN c := Fetch(sector)
    RETURN Get32(cache[c].data.bytes, off)
  END Word;

  PROCEDURE SetWord*(sector, off, value: INTEGER);
    VAR c: INTEGER;
  BEGIN c := Fetch(sector); Put32(cache[c].data.bytes, off, value); cache[c].dirty := TRUE
  END SetWord;

  PROCEDURE Clear*(sector: INTEGER);
    VAR c: INTEGER;
  BEGIN c := Fetch(sector); CLEAR(cache[c].data); cache[c].dirty := TRUE END Clear;

  PROCEDURE ReadBytes*(sector, off: INTEGER; VAR data: ARRAY OF BYTE; start, count: INTEGER);
    VAR c, i: INTEGER;
  BEGIN c := Fetch(sector);
    FOR i := 0 TO count - 1 DO data[start + i] := cache[c].data.bytes[off + i] END
  END ReadBytes;

  PROCEDURE WriteBytes*(sector, off: INTEGER; data: ARRAY OF BYTE; start, count: INTEGER);
    VAR c, i: INTEGER;
  BEGIN c := Fetch(sector);
    FOR i := 0 TO count - 1 DO cache[c].data.bytes[off + i] := data[start + i] END;
    cache[c].dirty := TRUE
  END WriteBytes;

  PROCEDURE Valid*(sector: INTEGER): BOOLEAN;
  BEGIN RETURN (sector >= 1) & (sector < nextUnused) END Valid;

  PROCEDURE CheckPage*(sector, magic: INTEGER): BOOLEAN;
    VAR good: BOOLEAN;
  BEGIN good := Valid(sector);
    IF good THEN good := Word(sector, 0) = magic END;
    IF ~good THEN res := Corrupt END
    RETURN good
  END CheckPage;

  PROCEDURE Allocate*(): INTEGER;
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
    ELSIF nextUnused < capacity THEN sector := nextUnused; INC(nextUnused)
    ELSE res := NoSpace
    END;
    IF sector # 0 THEN headerDirty := TRUE; Clear(sector) END
    RETURN sector
  END Allocate;

  PROCEDURE Free*(sector: INTEGER);
  BEGIN SetWord(sector, 0, freeHead); freeHead := sector; headerDirty := TRUE END Free;

  PROCEDURE Sync*(): BOOLEAN;
    VAR i: INTEGER; v: VolumePtr;
  BEGIN res := OK;
    IF ~mounted THEN res := NotMounted
    ELSE
      IF headerDirty THEN
        i := Fetch(0); v := VolumeView(i);
        v.magic := SuperMagic; v.version := 1; v.sectorSize := SectorSize;
        v.capacity := capacity; v.freeHead := freeHead;
        v.nextUnused := nextUnused; v.directory := directory;
        cache[i].dirty := TRUE; headerDirty := FALSE
      END;
      FOR i := 0 TO cacheSize - 1 DO Flush(i) END
    END
    RETURN res = OK
  END Sync;

  PROCEDURE Format*(sectors, cached: INTEGER): BOOLEAN;
    VAR good: BOOLEAN; p: PagePtr;
  BEGIN res := OK; good := FALSE;
    IF users # 0 THEN res := Busy
    ELSIF (sectors < 3) OR (cached < 1) OR (cached > MaxCache) THEN res := BadArgument
    ELSE
      Configure(cached); capacity := sectors; nextUnused := 2;
      freeHead := 0; directory := 1; mounted := TRUE; headerDirty := TRUE;
      Clear(0); Clear(1);
      p := SYSTEM.VAL(PagePtr, Address(1)); p.magic := DirectoryMagic;
      Dirty(1); good := Sync()
    END
    RETURN good
  END Format;

  PROCEDURE Mount*(cached: INTEGER): BOOLEAN;
    VAR c: INTEGER; v: VolumePtr;
  BEGIN res := OK;
    IF mounted OR (users # 0) THEN res := Busy
    ELSIF (cached < 1) OR (cached > MaxCache) THEN res := BadArgument
    ELSE
      Configure(cached); c := Fetch(0); v := VolumeView(c);
      IF (v.magic # SuperMagic) OR (v.version # 1) OR (v.sectorSize # SectorSize) THEN res := Corrupt
      ELSE
        capacity := v.capacity; freeHead := v.freeHead;
        nextUnused := v.nextUnused; directory := v.directory;
        IF (capacity < 3) OR (nextUnused < 2) OR (nextUnused > capacity) OR (directory # 1) THEN res := Corrupt
        ELSIF (freeHead # 0) & ((freeHead < 2) OR ~Valid(freeHead)) THEN res := Corrupt
        ELSIF CheckPage(directory, DirectoryMagic) THEN mounted := TRUE; headerDirty := FALSE
        END
      END
    END
    RETURN res = OK
  END Mount;

  PROCEDURE Unmount*(): BOOLEAN;
    VAR good: BOOLEAN;
  BEGIN good := FALSE; res := OK;
    IF users # 0 THEN res := Busy
    ELSE good := Sync(); IF good THEN mounted := FALSE END
    END
    RETURN good
  END Unmount;
BEGIN
  ASSERT(SYSTEM.SIZE(INTEGER) = 4);
  ASSERT(SYSTEM.SIZE(VolumeHeader) = SectorSize);
  ASSERT(SYSTEM.SIZE(PageHeader) = SectorSize);
  ASSERT(SYSTEM.SIZE(SectorBuffer) = SectorSize);
  res := OK; mounted := FALSE; headerDirty := FALSE; users := 0; cacheSize := 0;
  capacity := 0; nextUnused := 0; freeHead := 0; directory := 0;
  cache[0] := NIL; cache[1] := NIL; cache[2] := NIL; cache[3] := NIL;
  cache[4] := NIL; cache[5] := NIL; cache[6] := NIL; cache[7] := NIL
END FlatDrive.
