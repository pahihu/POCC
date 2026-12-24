MODULE MathLibL;

CONST
  (* Various useful constants *)
  pi*        = 3.141592653589793;
  twoDivPi*  = 0.636619772367581;
  fourDivPi* = 1.273239544735163;
  piDivTwo*  = 1.570796326794897;
  piDivFour* = 0.785398163397448;
  ln2*       = 0.693147180559945;
  e*         = 2.718281828459045;

PROCEDURE Sqrt* ["sqrt"] (x: REAL): REAL;

PROCEDURE Ln* ["log"] (x: REAL): REAL;

PROCEDURE Exp* ["exp"] (x: REAL): REAL;

PROCEDURE Sin* ["sin"] (x: REAL): REAL;

PROCEDURE Cos* ["cos"] (x: REAL): REAL;

PROCEDURE ArcTan* ["atan"] (x: REAL): REAL;

END MathLibL.
(* vim:set ts=2 sw=2 et: *)
