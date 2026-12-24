MODULE MathLib;

CONST
  (* Various useful constants *)
  pi*        = 3.141592653589793;
  twoDivPi*  = 0.636619772367581;
  fourDivPi* = 1.273239544735163;
  piDivTwo*  = 1.570796326794897;
  piDivFour* = 0.785398163397448;
  ln2*       = 0.693147180559945;
  e*         = 2.718281828459045;

PROCEDURE Sqrt* ["comstime_host_sqrt"] (x: REAL): REAL;

PROCEDURE Ln* ["comstime_host_log"] (x: REAL): REAL;

PROCEDURE Exp* ["comstime_host_exp"] (x: REAL): REAL;

PROCEDURE Sin* ["comstime_host_sin"] (x: REAL): REAL;

PROCEDURE Cos* ["comstime_host_cos"] (x: REAL): REAL;

PROCEDURE ArcTan* ["comstime_host_atan"] (x: REAL): REAL;

END MathLib.
(* vim:set ts=2 sw=2 et: *)
