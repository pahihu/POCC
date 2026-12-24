MODULE FlatDrive;
  IMPORT SDCard, Config := FlatDriveConfig, SYSTEM;
  CONST
    SectorSize* = SDCard.SectorSize; MaxCache* = Config.MaxCache;
    OK* = 0; NotMounted* = 1; NotFound* = 2; Exists* = 3;
    BadName* = 4; Busy* = 5; NoSpace* = 6; BadArgument* = 7;
    EndOfFile* = 8; Corrupt* = 9; Closed* = 10; TooLarge* = 11;
    FormatVersion* = 3; DirectoryMagic* = 32524944H; SuperMagic = 3153464FH;
  TYPE
    Cache = RECORD sector: INTEGER; dirty: BOOLEAN; idx: INTEGER END;
  VAR
    res*: INTEGER;
    mounted*: BOOLEAN;
    capacity*, directory*: INTEGER;
    headerDirty: BOOLEAN;
    nextUnused, freeHead, victim, users: INTEGER;
    cache: ARRAY MaxCache OF Cache;
    buffers: ARRAY MaxCache OF SDCard.Sector;

  PROCEDURE SetResult*(code: INTEGER);
  BEGIN res := code END SetResult;

  PROCEDURE Retain*;
  BEGIN ASSERT(mounted); INC(users) END Retain;

  PROCEDURE Release*;
  BEGIN ASSERT(users > 0); DEC(users) END Release;

  PROCEDURE Get32*(data: ARRAY OF BYTE; off: INTEGER): INTEGER;
    VAR hi, value: INTEGER;
  BEGIN hi := data[off + 3]; value := data[off];
    IF hi >= 128 THEN DEC(hi, 256) END
    RETURN value + data[off + 1] * 256 + data[off + 2] * 65536 + hi * 1000000H
  END Get32;

  PROCEDURE Put32*(VAR data: ARRAY OF BYTE; off, value: INTEGER);
    VAR i: INTEGER;
  BEGIN FOR i := 0 TO 3 DO data[off + i] := value; value := ROR(value, 8) END
  END Put32;

  PROCEDURE Configure;
    VAR i: INTEGER;
  BEGIN victim := 0;
    FOR i := 0 TO MaxCache - 1 DO
      cache[i].sector := -1; cache[i].dirty := FALSE; cache[i].idx := i
    END
  END Configure;

  PROCEDURE Flush(c: INTEGER);
  BEGIN
    IF cache[c].dirty THEN
      SDCard.PutSector(cache[c].sector, buffers[cache[c].idx]);
      cache[c].dirty := FALSE
    END
  END Flush;

  PROCEDURE Fetch(sector: INTEGER): INTEGER;
    VAR i, found: INTEGER;
  BEGIN found := -1; i := 0;
    WHILE (i < MaxCache) & (found < 0) DO
      IF cache[i].sector = sector THEN found := i END;
      INC(i)
    END;
    IF found < 0 THEN
      found := victim; victim := (victim + 1) MOD MaxCache; Flush(found);
      SDCard.GetSector(sector, buffers[cache[found].idx]);
      cache[found].sector := sector; cache[found].dirty := FALSE
    END
    RETURN found
  END Fetch;

  PROCEDURE Address*(sector: INTEGER): INTEGER;
    (*View valid only until the next cache fetch. No sector copy is made.*)
    VAR c: INTEGER;
  BEGIN c := Fetch(sector)
    RETURN SYSTEM.ADR(buffers[cache[c].idx])
  END Address;

  PROCEDURE Dirty*(sector: INTEGER);
    VAR c: INTEGER;
  BEGIN c := Fetch(sector); cache[c].dirty := TRUE END Dirty;

  PROCEDURE Word*(sector, off: INTEGER): INTEGER;
    VAR c: INTEGER;
  BEGIN c := Fetch(sector)
    RETURN Get32(buffers[cache[c].idx], off)
  END Word;

  PROCEDURE SetWord*(sector, off, value: INTEGER);
    VAR c: INTEGER;
  BEGIN c := Fetch(sector); Put32(buffers[cache[c].idx], off, value); cache[c].dirty := TRUE
  END SetWord;

  PROCEDURE Clear*(sector: INTEGER);
    VAR c: INTEGER;
  BEGIN c := Fetch(sector); CLEAR(buffers[cache[c].idx]); cache[c].dirty := TRUE END Clear;

  PROCEDURE ReadBytes*(sector, off: INTEGER; VAR data: ARRAY OF BYTE; start, count: INTEGER);
    VAR c, i: INTEGER;
  BEGIN c := Fetch(sector);
    FOR i := 0 TO count - 1 DO data[start + i] := buffers[cache[c].idx][off + i] END
  END ReadBytes;

  PROCEDURE WriteBytes*(sector, off: INTEGER; data: ARRAY OF BYTE; start, count: INTEGER);
    VAR c, i: INTEGER;
  BEGIN c := Fetch(sector);
    FOR i := 0 TO count - 1 DO buffers[cache[c].idx][off + i] := data[start + i] END;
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

  PROCEDURE Sync*();
    VAR i, c: INTEGER;
  BEGIN res := OK;
    IF ~mounted THEN res := NotMounted
    ELSE
      IF headerDirty THEN
        c := Fetch(0);
        Put32(buffers[cache[c].idx], 0, SuperMagic);
        Put32(buffers[cache[c].idx], 4, FormatVersion);
        Put32(buffers[cache[c].idx], 8, SectorSize);
        Put32(buffers[cache[c].idx], 12, capacity);
        Put32(buffers[cache[c].idx], 16, freeHead);
        Put32(buffers[cache[c].idx], 20, nextUnused);
        Put32(buffers[cache[c].idx], 24, directory);
        cache[c].dirty := TRUE; headerDirty := FALSE
      END;
      FOR i := 0 TO MaxCache - 1 DO Flush(i) END
    END
  END Sync;

  PROCEDURE Format*(sectors: INTEGER);
  BEGIN res := OK;
    IF users # 0 THEN res := Busy
    ELSIF sectors < 3 THEN res := BadArgument
    ELSE
      Configure; capacity := sectors; nextUnused := 2;
      freeHead := 0; directory := 1; mounted := TRUE; headerDirty := TRUE;
      Clear(0); Clear(1);
      SetWord(1, 0, DirectoryMagic); Sync()
    END
  END Format;

  PROCEDURE Mount*();
  BEGIN res := OK;
    IF mounted OR (users # 0) THEN res := Busy
    ELSE
      Configure;
      IF (Word(0, 0) # SuperMagic) OR (Word(0, 4) # FormatVersion) OR (Word(0, 8) # SectorSize) THEN res := Corrupt
      ELSE
        capacity := Word(0, 12); freeHead := Word(0, 16);
        nextUnused := Word(0, 20); directory := Word(0, 24);
        IF (capacity < 3) OR (nextUnused < 2) OR (nextUnused > capacity) OR (directory # 1) THEN res := Corrupt
        ELSIF (freeHead # 0) & ((freeHead < 2) OR ~Valid(freeHead)) THEN res := Corrupt
        ELSIF CheckPage(directory, DirectoryMagic) THEN mounted := TRUE; headerDirty := FALSE
        END
      END
    END
  END Mount;

  PROCEDURE Unmount*();
  BEGIN res := OK;
    IF users # 0 THEN res := Busy
    ELSE Sync(); IF res = OK THEN mounted := FALSE END
    END
  END Unmount;
BEGIN
  ASSERT(MaxCache >= 1);
  ASSERT(SYSTEM.SIZE(INTEGER) = 4);
  ASSERT(SYSTEM.SIZE(SDCard.Sector) = SectorSize);
  res := OK; mounted := FALSE; headerDirty := FALSE; users := 0;
  capacity := 0; nextUnused := 0; freeHead := 0; directory := 0;
  Configure
END FlatDrive.
