MODULE MathCore;
  IMPORT Machine, MathLib, MathLibL;

  PROCEDURE sqrt*(x: REAL): REAL;
    VAR y: REAL;
  BEGIN IF Machine.RealSize = 8 THEN y := MathLibL.Sqrt(x) ELSE y := MathLib.Sqrt(x) END
    RETURN y
  END sqrt;

  PROCEDURE ln*(x: REAL): REAL;
    VAR y: REAL;
  BEGIN IF Machine.RealSize = 8 THEN y := MathLibL.Ln(x) ELSE y := MathLib.Ln(x) END
    RETURN y
  END ln;

  PROCEDURE exp*(x: REAL): REAL;
    VAR y: REAL;
  BEGIN IF Machine.RealSize = 8 THEN y := MathLibL.Exp(x) ELSE y := MathLib.Exp(x) END
    RETURN y
  END exp;

  PROCEDURE sin*(x: REAL): REAL;
    VAR y: REAL;
  BEGIN IF Machine.RealSize = 8 THEN y := MathLibL.Sin(x) ELSE y := MathLib.Sin(x) END
    RETURN y
  END sin;

  PROCEDURE cos*(x: REAL): REAL;
    VAR y: REAL;
  BEGIN IF Machine.RealSize = 8 THEN y := MathLibL.Cos(x) ELSE y := MathLib.Cos(x) END
    RETURN y
  END cos;

  PROCEDURE arctan*(x: REAL): REAL;
    VAR y: REAL;
  BEGIN IF Machine.RealSize = 8 THEN y := MathLibL.ArcTan(x) ELSE y := MathLib.ArcTan(x) END
    RETURN y
  END arctan;

END MathCore.
