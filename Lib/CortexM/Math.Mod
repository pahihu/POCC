MODULE Math;
  IMPORT MathLib;

  CONST
    pi*        = MathLib.pi;
    twoDivPi*  = MathLib.twoDivPi;
    fourDivPi* = MathLib.fourDivPi;
    piDivTwo*  = MathLib.piDivTwo;
    piDivFour* = MathLib.piDivFour;
    ln2*       = MathLib.ln2;
    e*         = MathLib.e;

  PROCEDURE sqrt* ["sqrtf"](x: REAL): REAL;
  PROCEDURE ln* ["logf"](x: REAL): REAL;
  PROCEDURE exp* ["expf"](x: REAL): REAL;
  PROCEDURE sin* ["sinf"](x: REAL): REAL;
  PROCEDURE cos* ["cosf"](x: REAL): REAL;
  PROCEDURE arctan* ["atanf"](x: REAL): REAL;
END Math.
