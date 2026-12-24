MODULE Reals;
  IMPORT Machine, SYSTEM;

  TYPE Decimal = RECORD
    digit: ARRAY Machine.RealDecimalDigits OF BYTE;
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

  PROCEDURE Decode(mantissa, exponent: INTEGER; VAR d: Decimal);
    VAR factor, step: INTEGER;
  BEGIN
    IF exponent = 0 THEN
      IF mantissa # 0 THEN exponent := -Machine.RealMaxPlaces END
    ELSE
      INC(mantissa, Machine.RealFractionBase);
      DEC(exponent, Machine.RealExponentBias + Machine.RealFractionBits)
    END;
    WHILE (exponent < 0) & ~ODD(mantissa) & (mantissa # 0) DO
      mantissa := mantissa DIV 2; INC(exponent)
    END;
    d.count := 0; d.scale := 0;
    REPEAT
      d.digit[d.count] := mantissa MOD 10; INC(d.count); mantissa := mantissa DIV 10
    UNTIL mantissa = 0;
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
      bits, mantissa, binaryExponent, exponent, first, last, total, i, j: INTEGER;
      sign: CHAR;
  BEGIN
    IF LEN(s) > 0 THEN
      s[0] := 0X;
      bits := SYSTEM.VAL(INTEGER, x); sign := "+";
      IF bits < 0 THEN sign := "-"; bits := bits - Machine.MostNeg END;
      binaryExponent := bits DIV Machine.RealFractionBase;
      mantissa := bits MOD Machine.RealFractionBase;
      IF binaryExponent = Machine.RealSpecialExponent THEN
        IF (mantissa # 0) & (LEN(s) >= 4) THEN s := "NaN"
        ELSIF (mantissa = 0) & (LEN(s) >= 5) THEN s := "+Inf"; s[0] := sign
        END
      ELSE
        IF places < 0 THEN places := 0
        ELSIF places > Machine.RealMaxPlaces THEN places := Machine.RealMaxPlaces
        END;
        Decode(mantissa, binaryExponent, d); exponent := 0;
        IF engineering THEN exponent := (d.count-1-d.scale) DIV 3 * 3 END;
        Round(d, d.scale+exponent-places);
        first := d.count-1-d.scale;
        IF engineering THEN exponent := first DIV 3 * 3
        ELSIF first < 0 THEN first := 0
        END;
        last := exponent-places; total := first-last+2;
        IF places > 0 THEN INC(total) END;
        IF engineering THEN
          INC(total, 4); IF ABS(exponent) >= 100 THEN INC(total) END
        END;
        IF total < LEN(s) THEN
          s[0] := sign; j := 1;
          FOR i := first TO last BY -1 DO
            IF i = exponent-1 THEN s[j] := "."; INC(j) END;
            s[j] := Digit(d, i); INC(j)
          END;
          IF engineering THEN
            s[j] := "E"; s[j+1] := "+";
            IF exponent < 0 THEN s[j+1] := "-"; exponent := -exponent END;
            INC(j, 2);
            IF exponent >= 100 THEN s[j] := CHR(ORD("0") + exponent DIV 100); INC(j) END;
            s[j] := CHR(ORD("0") + exponent DIV 10 MOD 10);
            s[j+1] := CHR(ORD("0") + exponent MOD 10); INC(j, 2)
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
