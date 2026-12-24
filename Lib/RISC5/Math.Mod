MODULE Math;   (*Standard functions;  NW 12.10.2013*)

  (*Hex REAL literals keep the range-reduction splits exact in ORP.*)
  CONST
    pi*        = 040490FDBR;
    twoDivPi*  = 03F22F983R;
    fourDivPi* = 03FA2F983R;
    piDivTwo*  = 03FC90FDBR;
    piDivFour* = 03F490FDBR;
    ln2*       = 03F317218R;
    e*         = 0402DF854R;

    MinNormal = 00800000R;
    Ln2Hi = 3F317200R;
    Ln2Lo = 35BFBE8ER;

  PROCEDURE sqrt*(x: REAL): REAL;
    CONST c1 = 0.70710680;   (* 1/sqrt(2) *)
      c2 = 0.590162067;
      c3 = 1.4142135;  (*sqrt(2)*)
    VAR s: REAL; e: INTEGER;
  BEGIN ASSERT(x >= 0.0);
    IF x > 0.0 THEN
      ASSERT(x >= MinNormal); UNPK(x, e);
      s := c2*(x+c1);
      s := s + (x/s);
      s := 0.25*s + x/s;
      s := 0.5 * (s + x/s);
      IF ODD(e) THEN s := c3*s END ;
      PACK(s, e DIV 2)
    ELSE s := 0.0
    END ;
    RETURN s
  END sqrt;

  PROCEDURE exp*(x: REAL): REAL;
    CONST invLn2 = 3FB8AA3BR;
      zeroLimit = -42AEAC4FR; (*lowest argument with a normal result*)
      maxArgument = 42B17217R; (*highest argument with a finite result*)
    VAR n: INTEGER; k, r, p: REAL;
  BEGIN
    ASSERT(x <= maxArgument);
    p := 0.0;
    IF x >= zeroLimit THEN
      n := FLOOR(x * invLn2 + 0.5); k := FLT(n);
      r := (x - k * Ln2Hi) - k * Ln2Lo;
      p := 1.0 + r * (1.0 + r * (0.5 + r * (0.1666666666666667 +
          r * (0.0416666666666667 + r * (0.008333333333333333 +
          r * (0.001388888888888889 + r * 0.0001984126984126984))))));
      PACK(p, n)
    END
    RETURN p
  END exp;

  PROCEDURE ln*(x: REAL): REAL;
    CONST sqrt2 = 1.4142135623730951;
    VAR e: INTEGER; k, z, p: REAL;
  BEGIN
    ASSERT(x >= MinNormal); UNPK(x, e);
    IF x > sqrt2 THEN x := x * 0.5; INC(e) END;
    x := (x - 1.0) / (x + 1.0); z := x*x; k := FLT(e);
    p := 2.0*x * (1.0 + z * (0.3333333333333333 + z * (0.2 +
         z * (0.1428571428571429 + z * 0.1111111111111111))));
    RETURN k * Ln2Hi + (p + k * Ln2Lo)
  END ln;

  PROCEDURE Reduce(x: REAL; VAR r: REAL; VAR n: INTEGER);
    VAR k: REAL;
  BEGIN
    ASSERT(ABS(x) <= 1.0E6);
    n := FLOOR(x * twoDivPi + 0.5); k := FLT(n);
    (*Hexadecimal digits of pi/2 split into exactly representable products.
      At this input limit |n| * 25 fits in the REAL significand.*)
    r := x - k * 3FC80000R;
    r := r - k * 3C000000R;
    r := r - k * 39800000R;
    r := r - k * 39700000R;
    r := r - k * 37300000R;
    r := r - k * 34A00000R;
    r := r - k * 32800000R;
    r := r - k * 30885A31R
  END Reduce;

  PROCEDURE Trig(x: REAL; quarter: INTEGER): REAL;
    VAR n: INTEGER; r, z, p: REAL;
  BEGIN
    Reduce(x, r, n); INC(n, quarter);
    IF ABS(r) < 1.0E-4 THEN
      IF ODD(n) THEN p := 1.0 ELSE p := r END
    ELSE
      z := r*r;
      IF ODD(n) THEN
        p := 1.0 + z * (-0.5 + z * (0.0416666666666667 +
             z * (-0.001388888888888889 + z * (0.00002480158730158730 +
             z * (-2.755731922398589E-7 + z * 2.087675698786810E-9)))))
      ELSE
        p := r + r*z * (-0.1666666666666667 + z * (0.008333333333333333 +
             z * (-0.0001984126984126984 + z * (2.755731922398589E-6 -
             z * 2.505210838544172E-8))))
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
    VAR a, r, z, p: REAL;
  BEGIN
    a := ABS(x);
    IF a >= 1.0E8 THEN p := piDivTwo
    ELSIF a < 1.0E-4 THEN p := a
    ELSE
      IF a > tan3Pi8 THEN r := 1.0/a
      ELSIF a > tanPi8 THEN r := (a - 1.0)/(a + 1.0)
      ELSE r := a
      END;
      z := r*r;
      p := r + r*z * (-0.3333333333333333 + z * (0.2 +
           z * (-0.1428571428571429 + z * (0.1111111111111111 +
           z * (-0.09090909090909091 + z * (0.07692307692307692 +
           z * (-0.06666666666666667 + z * (0.05882352941176471 -
           z * 0.05263157894736842))))))));
      IF a > tan3Pi8 THEN p := piDivTwo - p
      ELSIF a > tanPi8 THEN p := piDivFour + p
      END
    END;
    IF x < 0.0 THEN p := -p END
    RETURN p
  END arctan;

END Math.
