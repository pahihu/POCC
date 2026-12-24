MODULE FlatDrive;
  CONST
    SectorSize* = 1024;
    OK* = 0; NotMounted* = 1; NotFound* = 2; Exists* = 3;
    BadName* = 4; Busy* = 5; NoSpace* = 6; BadArgument* = 7;
    EndOfFile* = 8; Corrupt* = 9; Closed* = 10; TooLarge* = 11;
  VAR res*: INTEGER; mounted*: BOOLEAN; users: INTEGER;

  PROCEDURE NativeMount ["flat_mount"](): INTEGER;
  PROCEDURE NativeUnmount ["flat_unmount"];
  PROCEDURE NativeSync ["flat_sync"](): INTEGER;
  PROCEDURE SetResult*(code: INTEGER);
  BEGIN res := code
  END SetResult;
  PROCEDURE Retain*;
  BEGIN ASSERT(mounted); INC(users)
  END Retain;
  PROCEDURE Release*;
  BEGIN ASSERT(users > 0); DEC(users)
  END Release;
  PROCEDURE Get32*(data: ARRAY OF BYTE; off: INTEGER): INTEGER;
    VAR hi, low: INTEGER;
  BEGIN low := data[off]; hi := data[off + 3]; IF hi >= 128 THEN DEC(hi, 256) END
    RETURN low + data[off+1]*256 + data[off+2]*65536 + hi*1000000H
  END Get32;
  PROCEDURE Put32*(VAR data: ARRAY OF BYTE; off, value: INTEGER);
    VAR i: INTEGER;
  BEGIN FOR i := 0 TO 3 DO data[off+i] := value MOD 256; value := value DIV 256 END
  END Put32;
  PROCEDURE Mount*;
  BEGIN
    IF mounted THEN res := Busy
    ELSE res := NativeMount(); mounted := res = OK
    END
  END Mount;
  PROCEDURE Sync*;
  BEGIN
    IF mounted THEN res := NativeSync() ELSE res := NotMounted END
  END Sync;
  PROCEDURE Unmount*;
  BEGIN
    IF users # 0 THEN res := Busy
    ELSE Sync; IF res = OK THEN NativeUnmount; mounted := FALSE END
    END
  END Unmount;
END FlatDrive.
