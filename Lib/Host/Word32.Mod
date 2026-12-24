MODULE Word32;
  PROCEDURE Rotate* ["pocc_host_ror32"](value, bits: INTEGER): INTEGER;
  PROCEDURE LoadLE* ["pocc_host_load32le"](address: INTEGER): INTEGER;
END Word32.
