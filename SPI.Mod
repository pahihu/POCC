MODULE SPI;

IMPORT SYSTEM;

CONST
  (* SPI registers *)
  SPIData = -48;
  SPICtrl = -44;
  SPI0* = 0;
  SPI1* = 1;
  SPIFAST = {3};
  SPIWORD = {4};

TYPE
  Word* = ARRAY 4 OF BYTE;
  ConfigurePinsProc* = PROCEDURE;

VAR
  bus: SET;

PROCEDURE Select*(ctrl: SET);
BEGIN
  SYSTEM.PUT(SPICtrl, ctrl)
END Select;

PROCEDURE SetBus*(b: INTEGER);
BEGIN bus := {b} + SPIFAST; Select(bus)
END SetBus;


PROCEDURE SendByte*(data: BYTE);
BEGIN
  SYSTEM.PUT(SPIData, data);
  REPEAT UNTIL SYSTEM.BIT(SPICtrl, 0);
END SendByte;


PROCEDURE SendWord*(data: Word);
BEGIN
  SYSTEM.PUT(SPIData, data);
  REPEAT UNTIL SYSTEM.BIT(SPICtrl, 0);
END SendWord;


PROCEDURE ReceiveByte2*(VAR data: BYTE);
BEGIN
  SYSTEM.PUT(SPIData, 0FFH);
  REPEAT UNTIL SYSTEM.BIT(SPICtrl, 0);
  SYSTEM.GET(SPIData, data);
END ReceiveByte2;

PROCEDURE ReceiveByte*(): BYTE;
  VAR data: BYTE;
BEGIN ReceiveByte2(data); RETURN data
END ReceiveByte;


PROCEDURE ReceiveWord*(VAR data: Word);
BEGIN
  SYSTEM.PUT(SPIData, 0FFH);
  REPEAT UNTIL SYSTEM.BIT(SPICtrl, 0);
  SYSTEM.GET(SPIData, data);
END ReceiveWord;


PROCEDURE Send*(b: ARRAY OF BYTE);
VAR
  i: INTEGER;
BEGIN
  FOR i := 0 TO LEN(b) - 1 DO
    SYSTEM.PUT(SPIData, b[i]);
    REPEAT UNTIL SYSTEM.BIT(SPICtrl, 0);
  END
END Send;


PROCEDURE Receive*(VAR b: ARRAY OF BYTE);
VAR
  i: INTEGER;
BEGIN
  FOR i := 0 TO LEN(b) - 1 DO
    SYSTEM.PUT(SPIData, 0FFH);
    REPEAT UNTIL SYSTEM.BIT(SPICtrl, 0);
    SYSTEM.GET(SPIData, b[i]);
  END
END Receive;

PROCEDURE Init*(bus: INTEGER; ConfigurePins: ConfigurePinsProc);
BEGIN ASSERT(bus IN {SPI0, SPI1});
  ConfigurePins();
  SetBus(bus)
END Init;

END SPI.
