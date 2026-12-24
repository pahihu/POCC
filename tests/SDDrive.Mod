MODULE SDDrive;
  (*Test driver only. Public sector signatures match the supplied SDDrive.def.*)
  IMPORT SYSTEM;
  CONST BlockSize = 512; SectorSize* = 2 * BlockSize; Slots = 24;
  TYPE Sector* = ARRAY SectorSize OF BYTE;
  VAR reads*, writes*: INTEGER;
    capacity, imageData, imageSize, roots, leaves, leafStart, dataStart, imageEnd: INTEGER;
    large: BOOLEAN;
    tags: ARRAY Slots OF INTEGER;
    media: ARRAY Slots OF Sector;

  PROCEDURE Word(VAR s: Sector; off, value: INTEGER);
    VAR i: INTEGER;
  BEGIN
    FOR i := 0 TO 3 DO s[off + i] := value; value := ROR(value, 8) END
  END Word;

  PROCEDURE Reset*(sectors: INTEGER);
    VAR i: INTEGER;
  BEGIN capacity := sectors; reads := 0; writes := 0; large := FALSE;
    FOR i := 0 TO Slots - 1 DO tags[i] := -1 END
  END Reset;

  PROCEDURE LargeImage*(full: BOOLEAN);
  BEGIN
    IF full THEN imageData := 2097152; imageSize := 7FFFFFFFH
    ELSE imageData := 64262; imageSize := imageData * SectorSize
    END;
    leaves := (imageData + 253) DIV 254; roots := (leaves + 252) DIV 253;
    leafStart := 2 + roots; dataStart := leafStart + leaves; imageEnd := dataStart + imageData;
    Reset(imageEnd + 16); large := TRUE
  END LargeImage;

  PROCEDURE Generate(number: INTEGER; VAR s: Sector);
    VAR i, page, item: INTEGER;
  BEGIN
    IF number = 0 THEN
      Word(s, 0, 3153464FH); Word(s, 4, 3); Word(s, 8, SectorSize);
      Word(s, 12, capacity); Word(s, 20, imageEnd); Word(s, 24, 1)
    ELSIF number = 1 THEN
      Word(s, 0, 32524944H);
      s[8] := ORD("l"); s[9] := ORD("a"); s[10] := ORD("r");
      s[11] := ORD("g"); s[12] := ORD("e");
      Word(s, 28, imageSize); Word(s, 32, 123); Word(s, 36, 2)
    ELSIF (number >= 2) & (number < leafStart) THEN
      page := number - 2; Word(s, 0, 31584449H);
      IF page + 1 < roots THEN Word(s, 4, number + 1) END;
      IF page > 0 THEN Word(s, 8, number - 1) END;
      FOR i := 0 TO 252 DO
        item := page * 253 + i;
        IF item < leaves THEN Word(s, 12 + i * 4, leafStart + item) END
      END
    ELSIF (number >= leafStart) & (number < dataStart) THEN
      page := number - leafStart; Word(s, 0, 3146414CH);
      IF page + 1 < leaves THEN Word(s, 4, number + 1) END;
      FOR i := 0 TO 253 DO
        item := page * 254 + i;
        IF item < imageData THEN Word(s, 8 + i * 4, dataStart + item) END
      END
    ELSIF (number >= dataStart) & (number < imageEnd) THEN
      FOR i := 0 TO SectorSize - 1 DO s[i] := (number - dataStart) MOD 251 END
    END
  END Generate;

  PROCEDURE GetSector*(sectorNumber: INTEGER; VAR sector: Sector);
    VAR i, found, adr: INTEGER;
      s: Sector;
  BEGIN ASSERT((sectorNumber >= 0) & (sectorNumber < capacity)); INC(reads);
    found := -1;
    FOR i := 0 TO Slots - 1 DO IF tags[i] = sectorNumber THEN found := i END END;
    adr := SYSTEM.ADR(sector);
    IF found >= 0 THEN
      SYSTEM.COPY(SYSTEM.ADR(media[found]), adr, SectorSize DIV 4)
    ELSIF large THEN
      FOR i := 0 TO SectorSize - 1 DO s[i] := 0 END;
      Generate(sectorNumber, s); SYSTEM.COPY(SYSTEM.ADR(s), adr, SectorSize DIV 4)
    ELSE
      FOR i := 0 TO SectorSize - 1 DO SYSTEM.PUT(adr + i, 0X) END
    END
  END GetSector;

  PROCEDURE PutSector*(sectorNumber: INTEGER; VAR sector: Sector);
    VAR i, found, empty: INTEGER;
  BEGIN ASSERT((sectorNumber >= 0) & (sectorNumber < capacity));
    INC(writes); found := -1; empty := -1;
    FOR i := 0 TO Slots - 1 DO
      IF tags[i] = sectorNumber THEN found := i END;
      IF tags[i] < 0 THEN empty := i END
    END;
    IF found < 0 THEN found := empty END;
    ASSERT(found >= 0); tags[found] := sectorNumber;
    SYSTEM.COPY(SYSTEM.ADR(sector), SYSTEM.ADR(media[found]), SectorSize DIV 4)
  END PutSector;
BEGIN Reset(64)
END SDDrive.
