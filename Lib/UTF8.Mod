MODULE UTF8;
  CONST rejectNul* = 0; more* = -1; invalid* = -2;

  TYPE Decoder* = RECORD
    code, left, low, high: INTEGER;
    noNul: BOOLEAN
  END;

  PROCEDURE InitOptions*(VAR d: Decoder; options: SET);
  BEGIN
    d.left := 0; d.noNul := rejectNul IN options
  END InitOptions;

  (*Initialize a decoder that accepts U+0000.*)
  PROCEDURE Init*(VAR d: Decoder);
  BEGIN
    InitOptions(d, {})
  END Init;

  (*Return a scalar, more for an unfinished sequence, or invalid on error.
    An invalid byte resets the sequence and retains the selected NUL policy.*)
  PROCEDURE Feed*(VAR d: Decoder; b: BYTE): INTEGER;
    VAR code: INTEGER;
  BEGIN
    code := invalid;
    IF d.left > 0 THEN
      IF (b >= d.low) & (b <= d.high) THEN
        d.code := d.code*64 + (b-80H); DEC(d.left);
        d.low := 80H; d.high := 0BFH;
        IF d.left = 0 THEN code := d.code ELSE code := more END
      ELSE d.left := 0
      END
    ELSIF b < 80H THEN
      IF (b # 0) OR ~d.noNul THEN code := b END
    ELSIF (b >= 0C2H) & (b <= 0F4H) THEN
      d.low := 80H; d.high := 0BFH; code := more;
      IF b < 0E0H THEN
        d.code := b-0C0H; d.left := 1
      ELSIF b < 0F0H THEN
        d.code := b-0E0H; d.left := 2;
        IF b = 0E0H THEN d.low := 0A0H ELSIF b = 0EDH THEN d.high := 9FH END
      ELSE
        d.code := b-0F0H; d.left := 3;
        IF b = 0F0H THEN d.low := 90H ELSIF b = 0F4H THEN d.high := 8FH END
      END
    END
    RETURN code
  END Feed;

END UTF8.
