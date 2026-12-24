MODULE Word32;
  IMPORT SYSTEM;
  PROCEDURE* Rotate*(value, bits: INTEGER): INTEGER;
  BEGIN RETURN ROR(value, bits)
  END Rotate;
  PROCEDURE* LoadLE*(address: INTEGER): INTEGER;
    VAR value: INTEGER;
  BEGIN SYSTEM.GET(address, value)
    RETURN value
  END LoadLE;
END Word32.
