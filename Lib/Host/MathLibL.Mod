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

PROCEDURE sqrt* ["pocc_host_sqrt"] (x: REAL): REAL;

PROCEDURE ln* ["pocc_host_log"] (x: REAL): REAL;

PROCEDURE exp* ["pocc_host_exp"] (x: REAL): REAL;

PROCEDURE sin* ["pocc_host_sin"] (x: REAL): REAL;

PROCEDURE cos* ["pocc_host_cos"] (x: REAL): REAL;

PROCEDURE arctan* ["pocc_host_atan"] (x: REAL): REAL;

END MathLibL.
(* vim:set ts=2 sw=2 et: *)
