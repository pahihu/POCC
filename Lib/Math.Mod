MODULE Math;   (*Standard functions;  NW 12.10.2013*)

  IMPORT Machine, MathConst;

  CONST
    pi*        = MathConst.pi;
    twoDivPi*  = MathConst.twoDivPi;
    fourDivPi* = MathConst.fourDivPi;
    piDivTwo*  = MathConst.piDivTwo;
    piDivFour* = MathConst.piDivFour;
    ln2*       = MathConst.ln2;
    e*         = MathConst.e;

  PROCEDURE sqrt*(x: REAL): REAL;
    CONST c1 = 0.70710680;   (* 1/sqrt(2) *)
      c2 = 0.590162067;
      c3 = 1.4142135;  (*sqrt(2)*)
    VAR s, factor: REAL; e: INTEGER;
  BEGIN ASSERT(x >= 0.0);
    IF x > 0.0 THEN
      ASSERT(x >= MathConst.MinNormal); UNPK(x, e);
      s := c2*(x+c1);
      s := s + (x/s);
      s := 0.25*s + x/s;
      s := 0.5 * (s + x/s);
      factor := c3;
      IF Machine.RealSize = 8 THEN
        s := 0.5 * (s + x/s);
        factor := 1.4142135623730950488
      END;
      IF ODD(e) THEN s := factor*s END ;
      PACK(s, e DIV 2)
    ELSE s := 0.0
    END ;
    RETURN s
  END sqrt;

  PROCEDURE exp*(x: REAL): REAL;
    VAR n: INTEGER; k, r, p: REAL;
  BEGIN
    ASSERT(x <= MathConst.ExpFiniteLimit);
    p := 0.0;
    IF x >= MathConst.ExpNormalLimit THEN
      n := FLOOR(x * MathConst.InvLn2 + 0.5); k := FLT(n);
      r := (x - k * MathConst.Ln2Hi) - k * MathConst.Ln2Lo;
      p := 0.0001984126984126984;
      IF Machine.RealSize = 8 THEN
        p := p + r * (2.4801587301587302E-5 + r * (2.7557319223985891E-6 +
             r * (2.7557319223985888E-7 + r * (2.5052108385441720E-8 +
             r * (2.0876756987868100E-9 + r * (1.6059043836821613E-10 +
             r * (1.1470745597729725E-11 + r * 7.6471637318198164E-13)))))))
      END;
      p := 1.0 + r * (1.0 + r * (0.5 + r * (0.1666666666666667 +
          r * (0.0416666666666667 + r * (0.008333333333333333 +
          r * (0.001388888888888889 + r * p))))));
      PACK(p, n)
    END
    RETURN p
  END exp;

  PROCEDURE ln*(x: REAL): REAL;
    CONST sqrt2 = 1.4142135623730951;
    VAR e: INTEGER; k, z, p: REAL;
  BEGIN
    ASSERT(x >= MathConst.MinNormal); UNPK(x, e);
    IF x > sqrt2 THEN x := x * 0.5; INC(e) END;
    x := (x - 1.0) / (x + 1.0); z := x*x; k := FLT(e);
    p := 0.1111111111111111;
    IF Machine.RealSize = 8 THEN
      p := p + z * (0.09090909090909091 + z * (0.07692307692307692 +
           z * (0.06666666666666667 + z * (0.05882352941176471 +
           z * (0.05263157894736842 + z * (0.04761904761904762 +
           z * 0.04347826086956522))))))
    END;
    p := 2.0*x * (1.0 + z * (0.3333333333333333 + z * (0.2 +
         z * (0.1428571428571429 + z * p))));
    RETURN k * MathConst.Ln2Hi + (p + k * MathConst.Ln2Lo)
  END ln;

  PROCEDURE Reduce(x: REAL; VAR r: REAL; VAR n: INTEGER);
    VAR k: REAL;
  BEGIN
    ASSERT(ABS(x) <= MathConst.TrigLimit);
    n := FLOOR(x * MathConst.twoDivPi + 0.5); k := FLT(n);
    (*The target's pi/2 pieces give exact products at this input limit.*)
    r := x - k * MathConst.Pi2Part1;
    r := r - k * MathConst.Pi2Part2;
    r := r - k * MathConst.Pi2Part3;
    r := r - k * MathConst.Pi2Part4;
    r := r - k * MathConst.Pi2Part5;
    r := r - k * MathConst.Pi2Part6;
    r := r - k * MathConst.Pi2Part7;
    r := r - k * MathConst.Pi2Part8
  END Reduce;

  PROCEDURE Trig(x: REAL; quarter: INTEGER): REAL;
    VAR n: INTEGER; r, z, p: REAL;
  BEGIN
    Reduce(x, r, n); INC(n, quarter);
    IF (ABS(r) < 1.0E-4) & ((Machine.RealSize = 4) OR (ABS(r) < 1.0E-8)) THEN
      IF ODD(n) THEN p := 1.0 ELSE p := r END
    ELSE
      z := r*r;
      IF ODD(n) THEN
        p := 2.087675698786810E-9;
        IF Machine.RealSize = 8 THEN
          p := p + z * (-1.1470745597729725E-11 + z * (4.7794773323873853E-14 -
               z * 1.5619206968586225E-16))
        END;
        p := 1.0 + z * (-0.5 + z * (0.0416666666666667 +
             z * (-0.001388888888888889 + z * (0.00002480158730158730 +
             z * (-2.755731922398589E-7 + z * p)))))
      ELSE
        p := -2.505210838544172E-8;
        IF Machine.RealSize = 8 THEN
          p := p + z * (1.6059043836821613E-10 + z * (-7.6471637318198164E-13 +
               z * 2.8114572543455206E-15))
        END;
        p := r + r*z * (-0.1666666666666667 + z * (0.008333333333333333 +
             z * (-0.0001984126984126984 + z * (2.755731922398589E-6 +
             z * p))))
      END
    END;
    IF ODD(n DIV 2) THEN p := -p END
    RETURN p
  END Trig;

  PROCEDURE sin*(x: REAL): REAL;
  BEGIN RETURN Trig(x, 0)
  END sin;

  PROCEDURE cos*(x: REAL): REAL;
  BEGIN RETURN Trig(x, 1)
  END cos;

  PROCEDURE arctan*(x: REAL): REAL;
    CONST tanPi8 = 0.4142135623730950; tan3Pi8 = 2.4142135623730950;
    VAR a, r, z, p, sign: REAL; i: INTEGER;
  BEGIN
    a := ABS(x);
    IF (Machine.RealSize = 4) & (a >= 1.0E8) THEN p := MathConst.piDivTwo
    ELSIF (a < 1.0E-4) & ((Machine.RealSize = 4) OR (a < 1.0E-8)) THEN p := a
    ELSE
      IF a > tan3Pi8 THEN r := 1.0/a
      ELSIF a > tanPi8 THEN r := (a - 1.0)/(a + 1.0)
      ELSE r := a
      END;
      z := r*r;
      p := -0.05263157894736842;
      IF Machine.RealSize = 8 THEN
        (*Include the odd terms through r^43 for the binary64 result.*)
        p := -1.0/43.0; sign := 1.0;
        FOR i := 41 TO 19 BY -2 DO
          p := sign/FLT(i) + z*p; sign := -sign
        END
      END;
      p := r + r*z * (-0.3333333333333333 + z * (0.2 +
           z * (-0.1428571428571429 + z * (0.1111111111111111 +
           z * (-0.09090909090909091 + z * (0.07692307692307692 +
           z * (-0.06666666666666667 + z * (0.05882352941176471 +
           z * p))))))));
      IF a > tan3Pi8 THEN p := MathConst.piDivTwo - p
      ELSIF a > tanPi8 THEN p := MathConst.piDivFour + p
      END
    END;
    IF x < 0.0 THEN p := -p END
    RETURN p
  END arctan;

END Math.
