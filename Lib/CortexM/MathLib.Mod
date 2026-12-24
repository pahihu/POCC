MODULE MathLib;
IMPORT MathConst;

CONST
  pi*        = MathConst.pi;
  twoDivPi*  = MathConst.twoDivPi;
  fourDivPi* = MathConst.fourDivPi;
  piDivTwo*  = MathConst.piDivTwo;
  piDivFour* = MathConst.piDivFour;
  ln2*       = MathConst.ln2;
  e*         = MathConst.e;

PROCEDURE Sqrt* ["sqrtf"] (x: REAL): REAL;

PROCEDURE Ln* ["logf"] (x: REAL): REAL;

PROCEDURE Exp* ["expf"] (x: REAL): REAL;

PROCEDURE Sin* ["sinf"] (x: REAL): REAL;

PROCEDURE Cos* ["cosf"] (x: REAL): REAL;

PROCEDURE ArcTan* ["atanf"] (x: REAL): REAL;

END MathLib.
(* vim:set ts=2 sw=2 et: *)
