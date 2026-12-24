MODULE RayUtils;
  IMPORT Math;

  TYPE Vector* = RECORD x*, y*, z*: REAL END;

  PROCEDURE Square*(x: REAL): REAL;
  BEGIN RETURN x * x
  END Square;

  PROCEDURE Magnitude*(x, y, z: REAL): REAL;
  BEGIN RETURN Math.sqrt(Square(x) + Square(y) + Square(z))
  END Magnitude;

  PROCEDURE UnitVector*(x, y, z: REAL; VAR out: Vector);
    VAR d: REAL;
  BEGIN
    d := 1.0 / Magnitude(x, y, z);
    out.x := x * d; out.y := y * d; out.z := z * d
  END UnitVector;

  PROCEDURE MinRoot*(a, b, c: REAL): REAL;
    VAR root, disc: REAL;
  BEGIN
    root := -1.0;
    IF a = 0.0 THEN
      IF b # 0.0 THEN root := -c / b END
    ELSE
      disc := Square(b) - 4.0 * a * c;
      IF disc >= 0.0 THEN
        disc := Math.sqrt(disc);
        IF a < 0.0 THEN disc := -disc END;
        root := (-b - disc) / (2.0 * a)
      END
    END
    RETURN root
  END MinRoot;
END RayUtils.
