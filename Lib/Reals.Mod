MODULE Reals;
  IMPORT Float32, SYSTEM;

  CONST FractionBase = 800000H; MaxPlaces = 149;
  TYPE Decimal = RECORD
    digit: ARRAY 113 OF BYTE; (*up to 112 digits for M*5^149, plus a rounding carry*)
    count, scale: INTEGER
  END;

  PROCEDURE Multiply(VAR d: Decimal; factor: INTEGER);
    VAR i, v, carry: INTEGER;
  BEGIN
    carry := 0;
    FOR i := 0 TO d.count-1 DO
      v := d.digit[i]*factor + carry;
      d.digit[i] := v MOD 10; carry := v DIV 10
    END;
    WHILE carry # 0 DO
      d.digit[d.count] := carry MOD 10; INC(d.count); carry := carry DIV 10
    END
  END Multiply;

  PROCEDURE Decode(bits: INTEGER; VAR d: Decimal);
    VAR mantissa, exponent, factor, step: INTEGER;
  BEGIN
    exponent := bits DIV FractionBase; mantissa := bits MOD FractionBase;
    IF exponent = 0 THEN exponent := -149
    ELSE INC(mantissa, FractionBase); DEC(exponent, 150)
    END;
    WHILE (exponent < 0) & ~ODD(mantissa) & (mantissa # 0) DO
      mantissa := mantissa DIV 2; INC(exponent)
    END;
    d.count := 0; d.scale := 0;
    REPEAT
      d.digit[d.count] := mantissa MOD 10; INC(d.count); mantissa := mantissa DIV 10
    UNTIL mantissa = 0;
    IF bits # 0 THEN
      (*For a negative binary exponent, M/2^k = (M*5^k)/10^k.*)
      IF exponent < 0 THEN
        d.scale := -exponent;
        WHILE exponent < 0 DO
          factor := 1;
          REPEAT factor := 5*factor; INC(exponent)
          UNTIL (exponent = 0) OR (factor = 78125);
          Multiply(d, factor)
        END
      ELSE
        WHILE exponent > 0 DO
          step := exponent; IF step > 16 THEN step := 16 END;
          Multiply(d, LSL(1, step)); DEC(exponent, step)
        END
      END
    END
  END Decode;

  PROCEDURE Round(VAR d: Decimal; drop: INTEGER);
    VAR i: INTEGER;
  BEGIN
    IF (drop > 0) & (drop <= d.count) & (d.digit[drop-1] >= 5) THEN
      i := drop;
      WHILE (i < d.count) & (d.digit[i] = 9) DO d.digit[i] := 0; INC(i) END;
      IF i = d.count THEN d.digit[i] := 1; INC(d.count)
      ELSE INC(d.digit[i])
      END
    END
  END Round;

  PROCEDURE Digit(VAR d: Decimal; power: INTEGER): CHAR;
    VAR k, value: INTEGER;
  BEGIN
    k := power + d.scale; value := 0;
    IF (k >= 0) & (k < d.count) THEN value := d.digit[k] END
    RETURN CHR(ORD("0") + value)
  END Digit;

  PROCEDURE Format(x: REAL; places: INTEGER; engineering: BOOLEAN; VAR s: ARRAY OF CHAR);
    VAR d: Decimal;
      raw, bits, exponent, first, last, total, i, j, extra: INTEGER; sign: CHAR;
  BEGIN
    IF LEN(s) > 0 THEN
      s[0] := 0X;
      raw := Float32.Bits(x); bits := raw MOD 40000000H + (raw DIV 40000000H MOD 2) * 40000000H; sign := "+";
      IF raw < 0 THEN sign := "-" END;
      IF bits >= 7F800000H THEN
        IF (bits > 7F800000H) & (LEN(s) >= 4) THEN s := "NaN"
        ELSIF (bits = 7F800000H) & (LEN(s) >= 5) THEN s := "+Inf"; s[0] := sign
        END
      ELSE
        IF places < 0 THEN places := 0 ELSIF places > MaxPlaces THEN places := MaxPlaces END;
        Decode(bits, d); exponent := 0; extra := 0;
        IF engineering THEN
          exponent := (d.count-1-d.scale) DIV 3 * 3; extra := 4
        END;
        Round(d, d.scale+exponent-places);
        first := d.count-1-d.scale;
        IF engineering THEN exponent := first DIV 3 * 3
        ELSIF first < 0 THEN first := 0
        END;
        last := exponent-places; total := first-last+2+extra;
        IF places > 0 THEN INC(total) END;
        IF total < LEN(s) THEN
          s[0] := sign; j := 1;
          FOR i := first TO last BY -1 DO
            IF i = exponent-1 THEN s[j] := "."; INC(j) END;
            s[j] := Digit(d, i); INC(j)
          END;
          IF engineering THEN
            s[j] := "E"; s[j+1] := "+";
            IF exponent < 0 THEN s[j+1] := "-"; exponent := -exponent END;
            s[j+2] := CHR(ORD("0") + exponent DIV 10);
            s[j+3] := CHR(ORD("0") + exponent MOD 10); INC(j, 4)
          END;
          s[j] := 0X
        END
      END
    END
  END Format;

  PROCEDURE RealToStrE*(x: REAL; digits: INTEGER; VAR s: ARRAY OF CHAR);
  BEGIN Format(x, digits, TRUE, s)
  END RealToStrE;

  PROCEDURE RealToStrF*(x: REAL; digits: INTEGER; VAR s: ARRAY OF CHAR);
  BEGIN Format(x, digits, FALSE, s)
  END RealToStrF;
END Reals.
