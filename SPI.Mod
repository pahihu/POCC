MODULE SPI;
  IMPORT SYSTEM;
  CONST
    SD* = 1; RTC* = 2; Word* = 16; Fast* = 8;
    Data = -48; Control = -44; TransferLimit = 100000;

  PROCEDURE Select*(control: INTEGER);
  BEGIN SYSTEM.PUT(Control, control)
  END Select;

  PROCEDURE Send*(value: INTEGER);
    VAR left: INTEGER;
  BEGIN SYSTEM.PUT(Data, value); left := TransferLimit;
    WHILE ~SYSTEM.BIT(Control, 0) & (left > 0) DO DEC(left) END;
    ASSERT(left > 0)
  END Send;

  PROCEDURE Receive*(): INTEGER;
    VAR value: INTEGER;
  BEGIN Send(-1); SYSTEM.GET(Data, value)
    RETURN value
  END Receive;

  PROCEDURE ByteIn*(): INTEGER;
  BEGIN RETURN Receive() MOD 100H
  END ByteIn;
END SPI.
