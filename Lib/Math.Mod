MODULE Math;
  IMPORT MathConst, MathCore;

  CONST
    pi*        = MathConst.pi;
    twoDivPi*  = MathConst.twoDivPi;
    fourDivPi* = MathConst.fourDivPi;
    piDivTwo*  = MathConst.piDivTwo;
    piDivFour* = MathConst.piDivFour;
    ln2*       = MathConst.ln2;
    e*         = MathConst.e;

  PROCEDURE sqrt*(x: REAL): REAL;
  BEGIN RETURN MathCore.sqrt(x)
  END sqrt;

  PROCEDURE ln*(x: REAL): REAL;
  BEGIN RETURN MathCore.ln(x)
  END ln;

  PROCEDURE exp*(x: REAL): REAL;
  BEGIN RETURN MathCore.exp(x)
  END exp;

  PROCEDURE sin*(x: REAL): REAL;
  BEGIN RETURN MathCore.sin(x)
  END sin;

  PROCEDURE cos*(x: REAL): REAL;
  BEGIN RETURN MathCore.cos(x)
  END cos;

  PROCEDURE arctan*(x: REAL): REAL;
  BEGIN RETURN MathCore.arctan(x)
  END arctan;

END Math.
