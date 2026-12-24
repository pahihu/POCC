MODULE ModbusWire;
  IMPORT SYSTEM;

  PROCEDURE CRC*(data: ARRAY OF BYTE; length: INTEGER): INTEGER;
    VAR i, j, crc, b: INTEGER;
  BEGIN
    crc := 0FFFFH;
    FOR i := 0 TO length - 1 DO
      b := data[i];
      crc := SYSTEM.VAL(INTEGER, SYSTEM.VAL(SET, crc) / SYSTEM.VAL(SET, b));
      FOR j := 1 TO 8 DO
        IF ODD(crc) THEN crc := SYSTEM.VAL(INTEGER, SYSTEM.VAL(SET, ASR(crc, 1)) / {15, 13, 0})
        ELSE crc := ASR(crc, 1)
        END
      END
    END
    RETURN crc
  END CRC;

  PROCEDURE LRC*(data: ARRAY OF BYTE; length: INTEGER): INTEGER;
    VAR i, sum: INTEGER;
  BEGIN
    sum := 0;
    FOR i := 0 TO length - 1 DO INC(sum, data[i]) END
    RETURN (-sum) MOD 256
  END LRC;

  PROCEDURE Hex*(digit: INTEGER): INTEGER;
  BEGIN
    IF digit < 10 THEN INC(digit, ORD("0")) ELSE INC(digit, ORD("A") - 10) END
    RETURN digit
  END Hex;

  PROCEDURE Unhex*(ch: CHAR): INTEGER;
    VAR digit: INTEGER;
  BEGIN
    digit := -1;
    IF (ch >= "0") & (ch <= "9") THEN digit := ORD(ch) - ORD("0")
    ELSIF (ch >= "A") & (ch <= "F") THEN digit := ORD(ch) - ORD("A") + 10
    ELSIF (ch >= "a") & (ch <= "f") THEN digit := ORD(ch) - ORD("a") + 10
    END
    RETURN digit
  END Unhex;

  PROCEDURE Encode*(VAR frame: ARRAY OF BYTE; length: INTEGER; rtu: BOOLEAN): INTEGER;
    VAR check, i, b, at: INTEGER;
  BEGIN
    IF rtu THEN
      check := CRC(frame, length);
      frame[length] := check MOD 256; frame[length + 1] := ASR(check, 8);
      INC(length, 2)
    ELSE
      frame[length] := LRC(frame, length);
      (*Expand backwards so input and output share the same frame buffer.*)
      FOR i := length TO 0 BY -1 DO
        b := frame[i]; at := i * 2 + 1;
        frame[at] := Hex(ASR(b, 4)); frame[at + 1] := Hex(b MOD 16)
      END;
      frame[0] := ORD(":"); length := (length + 1) * 2 + 1;
      frame[length] := 0DH; frame[length + 1] := 0AH; INC(length, 2)
    END;
    RETURN length
  END Encode;

END ModbusWire.
