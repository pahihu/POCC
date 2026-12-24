MODULE SDCard;
  (*SPI SD/MMC driver; logical sectors consist of two 512-byte blocks.*)
  IMPORT SYSTEM, SPI;
  CONST
    SectorLength* = 1024; SectorSize* = SectorLength; BlockSize = 512;
    ReadyLimit = 100000; InitLimit = 10000;
  TYPE Sector* = ARRAY SectorLength OF BYTE;
  VAR initialized, highCapacity, verify: BOOLEAN;

  PROCEDURE SPIIdle(count: INTEGER);
  BEGIN WHILE count > 0 DO SPI.Send(0FFH); DEC(count) END END SPIIdle;

  PROCEDURE WaitReady;
    VAR value, left: INTEGER;
  BEGIN left := ReadyLimit;
    REPEAT value := SPI.ByteIn(); DEC(left) UNTIL (value = 0FFH) OR (left = 0);
    ASSERT(value = 0FFH)
  END WaitReady;

  PROCEDURE Deselect;
  BEGIN SPI.Select(SPI.Fast); SPIIdle(1) END Deselect;

  PROCEDURE SPICmd(command, arg: INTEGER): INTEGER;
    VAR i, value, crc: INTEGER;
  BEGIN WaitReady;
    IF command = 0 THEN crc := 095H ELSIF command = 8 THEN crc := 087H ELSE crc := 0FFH END;
    SPI.Send(40H + command);
    FOR i := 24 TO 0 BY -8 DO SPI.Send(ROR(arg, i) MOD 100H) END;
    SPI.Send(crc); i := 32;
    REPEAT value := SPI.ByteIn(); DEC(i) UNTIL (value < 80H) OR (i = 0);
    ASSERT(value < 80H)
    RETURN value
  END SPICmd;

  PROCEDURE InitSPI;
    VAR response, retries, arg, ocr, value, i: INTEGER; version2, mmc: BOOLEAN;
  BEGIN initialized := FALSE; highCapacity := FALSE; mmc := FALSE;
    SPI.Select(0); SPIIdle(10);
    SPI.Select(SPI.SD);
    retries := InitLimit;
    REPEAT response := SPICmd(0, 0); DEC(retries) UNTIL (response = 1) OR (retries = 0);
    ASSERT(response = 1);
    response := SPICmd(8, 1AAH); version2 := response = 1;
    IF version2 THEN
      (*Consume all four R7 bytes and check voltage/echo pattern.*)
      value := SPI.ByteIn(); ASSERT(value = 0);
      value := SPI.ByteIn(); ASSERT(value = 0);
      value := SPI.ByteIn(); ASSERT(value = 1);
      value := SPI.ByteIn(); ASSERT(value = 0AAH)
    ELSE ASSERT(response = 5) (*idle plus illegal command: SD v1 or MMC*)
    END;
    arg := 0; IF version2 THEN arg := 40000000H END;
    retries := InitLimit;
    REPEAT
      response := SPICmd(55, 0);
      IF response = 5 THEN
        ASSERT(~version2); mmc := TRUE; response := SPICmd(1, 0)
      ELSE
        ASSERT((response = 0) OR (response = 1)); response := SPICmd(41, arg)
      END;
      ASSERT((response = 0) OR (response = 1));
      IF response # 0 THEN SPIIdle(1000) END;
      DEC(retries)
    UNTIL (response = 0) OR (retries = 0);
    ASSERT(response = 0);
    IF ~mmc THEN
      response := SPICmd(58, 0); ASSERT(response = 0);
      ocr := SPI.ByteIn(); FOR i := 1 TO 3 DO value := SPI.ByteIn() END;
      ASSERT(ocr >= 80H); highCapacity := version2 & (ocr MOD 80H >= 40H)
    END;
    IF ~highCapacity THEN response := SPICmd(16, BlockSize); ASSERT(response = 0) END;
    Deselect; initialized := TRUE
  END InitSPI;

  PROCEDURE Init*;
    (*The card normally initializes when this module is linked.*)
  BEGIN IF ~initialized THEN InitSPI END END Init;

  PROCEDURE SetVerify*(enabled: BOOLEAN);
  BEGIN verify := enabled END SetVerify;

  PROCEDURE SizeToSectors*(size: INTEGER): INTEGER;
  BEGIN ASSERT(size >= 0)
    RETURN size DIV SectorLength + ORD(size MOD SectorLength # 0)
  END SizeToSectors;

  PROCEDURE BlockAddress(block: INTEGER): INTEGER;
  BEGIN IF ~highCapacity THEN ASSERT(block <= 7FFFFFH); block := LSL(block, 9) END
    RETURN block
  END BlockAddress;

  PROCEDURE ReadSD(block, address: INTEGER; compare: BOOLEAN);
    VAR response, value, expected, i, left: INTEGER;
  BEGIN SPI.Select(SPI.Fast + SPI.SD);
    response := SPICmd(17, BlockAddress(block)); ASSERT(response = 0);
    left := ReadyLimit;
    REPEAT value := SPI.ByteIn(); DEC(left) UNTIL (value # 0FFH) OR (left = 0);
    ASSERT(value = 0FEH);
    SPI.Select(SPI.Word + SPI.Fast + SPI.SD);
    FOR i := 0 TO BlockSize - 4 BY 4 DO
      value := SPI.Receive();
      IF compare THEN SYSTEM.GET(address, expected); ASSERT(value = expected)
      ELSE SYSTEM.PUT(address, value) END;
      INC(address, 4)
    END;
    SPI.Select(SPI.Fast + SPI.SD);
    value := SPI.ByteIn(); value := SPI.ByteIn(); (*CRC16*)
    Deselect
  END ReadSD;

  PROCEDURE WriteSD(block, address: INTEGER);
    VAR response, value, i, left: INTEGER; b: BYTE;
  BEGIN SPI.Select(SPI.Fast + SPI.SD);
    response := SPICmd(24, BlockAddress(block)); ASSERT(response = 0);
    SPI.Send(0FFH); SPI.Send(0FEH);
    (*Byte writes also work with controllers whose WORD bit accelerates reads only.*)
    FOR i := 0 TO BlockSize - 1 DO SYSTEM.GET(address, b); SPI.Send(b); INC(address) END;
    SPI.Send(0FFH); SPI.Send(0FFH); (*CRC16, in byte mode*)
    left := ReadyLimit;
    REPEAT value := SPI.ByteIn(); DEC(left) UNTIL (value # 0FFH) OR (left = 0);
    ASSERT(value MOD 32 = 5); (*accepted data-response token*)
    WaitReady; Deselect
  END WriteSD;

  PROCEDURE GetSector*(src: INTEGER; VAR dst: Sector);
  BEGIN ASSERT(initialized); ASSERT((src >= 0) & (src <= 3FFFFFFFH));
    src := src * 2;
    ReadSD(src, SYSTEM.ADR(dst), FALSE);
    ReadSD(src + 1, SYSTEM.ADR(dst) + BlockSize, FALSE)
  END GetSector;

  PROCEDURE PutSector*(dst: INTEGER; VAR src: Sector);
  BEGIN ASSERT(initialized); ASSERT((dst >= 0) & (dst <= 3FFFFFFFH));
    dst := dst * 2;
    WriteSD(dst, SYSTEM.ADR(src)); WriteSD(dst + 1, SYSTEM.ADR(src) + BlockSize);
    IF verify THEN
      ReadSD(dst, SYSTEM.ADR(src), TRUE);
      ReadSD(dst + 1, SYSTEM.ADR(src) + BlockSize, TRUE)
    END
  END PutSector;
BEGIN verify := FALSE; InitSPI
END SDCard.
