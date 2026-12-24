MODULE SDCard;
  IMPORT SYSTEM;
  CONST BlockSize = 512; SectorLength* = 2 * BlockSize; SectorSize* = SectorLength;
    OffsetLo = 0E3000000H; OffsetHi = 0E3000008H; Slot = 0E3000010H;
    Operation = 0E3000020H; Status = 0E3000030H; Buffer = 0E3004000H;
  TYPE Sector* = ARRAY SectorSize OF BYTE;
  VAR verify: BOOLEAN;

  PROCEDURE Init*;
  BEGIN
  END Init;

  PROCEDURE SetVerify*(enabled: BOOLEAN);
  BEGIN verify := enabled
  END SetVerify;

  PROCEDURE SizeToSectors*(size: INTEGER): INTEGER;
  BEGIN ASSERT(size >= 0)
    RETURN size DIV SectorSize + ORD(size MOD SectorSize # 0)
  END SizeToSectors;

  PROCEDURE Select(sector, half: INTEGER);
  BEGIN ASSERT((sector >= 0) & (sector <= 3FFFFFFFH));
    SYSTEM.PUT(Slot, 0);
    SYSTEM.PUT(OffsetLo, LSL(sector, 10) + half * BlockSize);
    SYSTEM.PUT(OffsetHi, sector DIV 400000H)
  END Select;

  PROCEDURE Transfer(write, sector, half: INTEGER);
    VAR result: INTEGER;
  BEGIN Select(sector, half); SYSTEM.PUT(Operation, write);
    SYSTEM.GET(Status, result); ASSERT(result = 1)
  END Transfer;

  PROCEDURE GetSector*(src: INTEGER; VAR dst: Sector);
    VAR half, i, j, value: INTEGER;
  BEGIN
    FOR half := 0 TO 1 DO
      Transfer(0, src, half);
      FOR i := 0 TO BlockSize - 4 BY 4 DO
        SYSTEM.GET(Buffer + i, value); j := half * BlockSize + i;
        dst[j] := value; dst[j + 1] := ROR(value, 8) MOD 256;
        dst[j + 2] := ROR(value, 16) MOD 256; dst[j + 3] := ROR(value, 24) MOD 256
      END
    END
  END GetSector;

  PROCEDURE PutSector*(dst: INTEGER; VAR src: Sector);
    VAR half, i, j, value: INTEGER;
  BEGIN
    FOR half := 0 TO 1 DO
      FOR i := 0 TO BlockSize - 4 BY 4 DO
        j := half * BlockSize + i;
        value := src[j] + LSL(src[j + 1], 8) + LSL(src[j + 2], 16) + LSL(src[j + 3], 24);
        SYSTEM.PUT(Buffer + i, value)
      END;
      Transfer(1, dst, half);
      IF verify THEN
        Transfer(0, dst, half);
        FOR i := 0 TO BlockSize - 4 BY 4 DO
          SYSTEM.GET(Buffer + i, value);
          j := half * BlockSize + i;
          ASSERT((value MOD 256 = src[j]) & (ROR(value, 8) MOD 256 MOD 256 = src[j + 1]) &
            (ROR(value, 16) MOD 256 MOD 256 = src[j + 2]) & (ROR(value, 24) MOD 256 = src[j + 3]))
        END
      END
    END
  END PutSector;
END SDCard.
