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

PROCEDURE sqrt* ["sqrtf"] (x: REAL): REAL;

PROCEDURE ln* ["logf"] (x: REAL): REAL;

PROCEDURE exp* ["expf"] (x: REAL): REAL;

PROCEDURE sin* ["sinf"] (x: REAL): REAL;

PROCEDURE cos* ["cosf"] (x: REAL): REAL;

PROCEDURE arctan* ["atanf"] (x: REAL): REAL;

END MathLib.
(* vim:set ts=2 sw=2 et: *)
