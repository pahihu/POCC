MODULE SDCard;

IMPORT SPI, SYSTEM;

CONST

  NOCARD = 0;
  CmdSize = 6;
  BlockSize = 512;
  SectorSize* = 2 * BlockSize;

(* Commands *)
  GoIdleState      = 0;
  SendIfCond       = 8;
  ReadSingleBlock  = 17;
  WriteSingleBlock = 24;
  SendOpCond       = 41;
  AppCmd           = 55;
  WriteStartData   = 254;

(* Status codes *)
  NoError     = 0;
  InIdleState = 1;

TYPE
  Block = ARRAY BlockSize OF BYTE;
  Sector* = ARRAY SectorSize OF BYTE;
  CommandBlock* = ARRAY CmdSize OF BYTE;

VAR
  verify: BOOLEAN;

PROCEDURE SendCommand(command: BYTE; arg: INTEGER): INTEGER;
VAR
  i, res: INTEGER;
  crc: BYTE;
  cmd: CommandBlock;
BEGIN
  REPEAT UNTIL SPI.ReceiveByte() = 0FFH;
  IF command = GoIdleState THEN
    crc := 095H
  ELSIF command = SendIfCond THEN
    crc := 087H
  ELSE
    crc := 01H
  END;
  cmd[0] := command + 040H;
  cmd[1] := arg DIV 1000000H MOD 100H;
  cmd[2] := arg DIV 10000H MOD 100H;
  cmd[3] := arg DIV 100H MOD 100H;
  cmd[4] := arg;
  cmd[5] := crc;
  SPI.Send(cmd);
  i := 0;
  REPEAT
    res := SPI.ReceiveByte(); INC(i);
  UNTIL (res < 80H) OR (i = 32)
  RETURN res
END SendCommand;

PROCEDURE SizeToSectors*(size: INTEGER): INTEGER;
BEGIN
  RETURN ((size - 1) + SectorSize) DIV SectorSize
END SizeToSectors;

PROCEDURE* CompareBlocks(block, block1: Block);
VAR
  adr, adr1, data, data1, limit: INTEGER;
BEGIN
  adr := SYSTEM.ADR(block);
  adr1 := SYSTEM.ADR(block1);
  limit := adr + LEN(block);
  REPEAT
    SYSTEM.GET(adr, data); INC(adr, 4);
    SYSTEM.GET(adr1, data1); INC(adr1, 4)
  UNTIL (data # data1) OR (adr >= limit);
  ASSERT(data = data1) (*Error.data*)
END CompareBlocks;

PROCEDURE ReadBlock(sectorNumber: INTEGER; VAR block: Block);
VAR
  res: INTEGER;
  dummy: BYTE;
BEGIN
  SPI.SetBus(SPI.SPI0);
  res := SendCommand(ReadSingleBlock, sectorNumber);
  REPEAT UNTIL SPI.ReceiveByte() = 0FEH;
  SPI.Receive(block);
  (* Skip CRC bytes *)
  dummy := SPI.ReceiveByte();
  dummy := SPI.ReceiveByte();
END ReadBlock;

PROCEDURE WriteBlock(blockNumber: INTEGER; block: Block);
CONST
  timeout = 10000;
VAR
  block1: Block;
  i, res: INTEGER;
  ok: BOOLEAN;
  data: BYTE;
BEGIN
  SPI.SetBus(SPI.SPI0);
  res := SendCommand(WriteSingleBlock, blockNumber);
  SPI.SendByte(WriteStartData);
  SPI.Send(block);
  (* Checksum *)
  SPI.SendByte(0FFH);
  SPI.SendByte(0FFH);
  i := 0;
  REPEAT
    data := SPI.ReceiveByte();
    ok := data MOD 20H = 05H;
    INC(i)
  UNTIL ok OR (i = timeout);
  ASSERT(ok); (*Error.timeout*)
  IF verify THEN
    ReadBlock(blockNumber, block1);
    CompareBlocks(block, block1)
  END
END WriteBlock;

PROCEDURE PutSector*(sectorNumber: INTEGER; sector: Sector);
VAR
  block: Block;
  src, dst: INTEGER;
BEGIN
  src := SYSTEM.ADR(sector);
  dst := SYSTEM.ADR(block);
  SYSTEM.COPY(src, dst, BlockSize DIV 4);
  WriteBlock(sectorNumber * 2, block);
  src := SYSTEM.ADR(sector[BlockSize]);
  SYSTEM.COPY(src, dst, BlockSize DIV 4);
  WriteBlock(sectorNumber * 2 + 1, block)
END PutSector;

PROCEDURE GetSector*(sectorNumber: INTEGER; sector: Sector);
VAR
  block: Block;
  src, dst: INTEGER;
BEGIN
  ReadBlock(sectorNumber * 2, block);
  src := SYSTEM.ADR(block);
  dst := SYSTEM.ADR(sector);
  SYSTEM.COPY(src, dst, BlockSize DIV 4);
  ReadBlock(sectorNumber * 2 + 1, block);
  dst := SYSTEM.ADR(sector[BlockSize]);
  SYSTEM.COPY(src, dst, BlockSize DIV 4)
END GetSector;

PROCEDURE* SetVerify*(state: BOOLEAN);
BEGIN
  verify := state
END SetVerify;

PROCEDURE Init*();
CONST
  timeout = 10000;
VAR
  i, retries, res: INTEGER;
BEGIN
  SPI.SetBus(NOCARD);
  FOR i := 1 TO 10 DO SPI.SendByte(0FFH) END;
  SPI.SetBus(SPI.SPI0);

  res := SendCommand(GoIdleState, 0);
  ASSERT(res = InIdleState); (*Error.data*)
  res := SendCommand(SendIfCond, 01AAH);
  SPI.SendByte(0FFH);
  SPI.SendByte(0FFH);
  SPI.SendByte(0FFH);

  retries := 0;
  REPEAT
    res := SendCommand(AppCmd, 0);
    res := SendCommand(SendOpCond, 40000000H);
    FOR i := 1 TO 1000 DO
      SPI.SendByte(0FFH)
    END;
    INC(retries)
  UNTIL (res = NoError) OR (retries > timeout);
  ASSERT(res = NoError) (*Error.timeout*)
END Init;

BEGIN
  SetVerify(FALSE)
END SDCard.
