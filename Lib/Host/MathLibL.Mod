MODULE MathLibL;
IMPORT MathConst;

CONST
  pi*        = MathConst.pi;
  twoDivPi*  = MathConst.twoDivPi;
  fourDivPi* = MathConst.fourDivPi;
  piDivTwo*  = MathConst.piDivTwo;
  piDivFour* = MathConst.piDivFour;
  ln2*       = MathConst.ln2;
  e*         = MathConst.e;

PROCEDURE Sqrt* ["comstime_host_sqrt"] (x: REAL): REAL;

PROCEDURE Ln* ["comstime_host_log"] (x: REAL): REAL;

PROCEDURE Exp* ["comstime_host_exp"] (x: REAL): REAL;

PROCEDURE Sin* ["comstime_host_sin"] (x: REAL): REAL;

PROCEDURE Cos* ["comstime_host_cos"] (x: REAL): REAL;

PROCEDURE ArcTan* ["comstime_host_atan"] (x: REAL): REAL;

END MathLibL.
(* vim:set ts=2 sw=2 et: *)
