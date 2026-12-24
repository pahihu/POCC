MODULE VT100;
  IMPORT Input, Out, Timers, COberon;

  CONST
    Escape* = 27; Up* = 256; Down* = 257; Right* = 258; Left* = 259;
    Home* = 260; End* = 261; PageUp* = 262; PageDown* = 263; Delete* = 264;
    Unknown* = 265;
    Rows* = 24; Columns* = 80;
    SequenceTimeout = 60;

  VAR pending: INTEGER;

  PROCEDURE CSI;
  BEGIN Out.Char(CHR(Escape)); Out.Char("[")
  END CSI;

  PROCEDURE Move*(row, col: INTEGER);
  BEGIN CSI; Out.Int(row, 0); Out.Char(";"); Out.Int(col, 0); Out.Char("H")
  END Move;

  PROCEDURE Clear*;
  BEGIN CSI; Out.String("2J"); CSI; Out.Char("H")
  END Clear;

  PROCEDURE EraseLine*;
  BEGIN CSI; Out.Char("K")
  END EraseLine;

  PROCEDURE Reverse*(on: BOOLEAN);
  BEGIN CSI; IF on THEN Out.Char("7") ELSE Out.Char("0") END; Out.Char("m")
  END Reverse;

  PROCEDURE Wrap*(on: BOOLEAN);
  BEGIN CSI; Out.String("?7"); IF on THEN Out.Char("h") ELSE Out.Char("l") END
  END Wrap;

  PROCEDURE Bell*;
  BEGIN Out.Char(07X)
  END Bell;

  PROCEDURE ReadByte(): INTEGER;
    VAR ch: CHAR;
  BEGIN Input.Read(ch)
    RETURN ORD(ch)
  END ReadByte;

  PROCEDURE ReadContinuation(): INTEGER;
    VAR start, key: INTEGER;
  BEGIN
    start := Timers.Time();
    WHILE (Input.Available() = 0) & (Timers.Time() - start < SequenceTimeout) DO
      IF COberon.CurTask # NIL THEN COberon.Pause END
    END;
    key := -1;
    IF Input.Available() # 0 THEN key := ReadByte() END
    RETURN key
  END ReadContinuation;

  PROCEDURE Sequence(): INTEGER;
    VAR key, number, length: INTEGER; first: BOOLEAN;
  BEGIN
    number := 0; length := 0; first := TRUE; key := ReadContinuation();
    WHILE (key >= 32) & (key < 64) & (length < 24) DO
      IF (key >= ORD("0")) & (key <= ORD("9")) & first & (number < 100) THEN
        number := number * 10 + key - ORD("0")
      ELSE first := FALSE
      END;
      INC(length); key := ReadContinuation()
    END;
    IF key = ORD("A") THEN key := Up
    ELSIF key = ORD("B") THEN key := Down
    ELSIF key = ORD("C") THEN key := Right
    ELSIF key = ORD("D") THEN key := Left
    ELSIF key = ORD("F") THEN key := End
    ELSIF key = ORD("H") THEN key := Home
    ELSIF key = ORD("~") THEN
      IF (number = 1) OR (number = 7) THEN key := Home
      ELSIF number = 3 THEN key := Delete
      ELSIF (number = 4) OR (number = 8) THEN key := End
      ELSIF number = 5 THEN key := PageUp
      ELSIF number = 6 THEN key := PageDown
      ELSE key := Unknown
      END
    ELSE
      IF key = Escape THEN pending := Escape END;
      key := Unknown
    END
    RETURN key
  END Sequence;

  PROCEDURE ReadKey*(): INTEGER;
    VAR key, next: INTEGER;
  BEGIN
    IF pending >= 0 THEN key := pending; pending := -1 ELSE key := ReadByte() END;
    IF key = Escape THEN
      next := ReadContinuation();
      IF (next = ORD("[")) OR (next = ORD("O")) THEN key := Sequence()
      ELSE pending := next
      END
    END
    RETURN key
  END ReadKey;

BEGIN pending := -1
END VT100.
