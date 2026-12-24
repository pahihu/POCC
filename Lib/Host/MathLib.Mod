MODULE MathLib;

CONST
  (* Rounded by ORPC to the host's native REAL precision. *)
  pi*        = 3.14159265358979323846;
  twoDivPi*  = 0.63661977236758134308;
  fourDivPi* = 1.27323954473516268615;
  piDivTwo*  = 1.57079632679489661923;
  piDivFour* = 0.78539816339744830962;
  ln2*       = 0.69314718055994530942;
  e*         = 2.71828182845904523536;

PROCEDURE Sqrt* ["comstime_host_sqrt"] (x: REAL): REAL;

PROCEDURE Ln* ["comstime_host_log"] (x: REAL): REAL;

PROCEDURE Exp* ["comstime_host_exp"] (x: REAL): REAL;

PROCEDURE Sin* ["comstime_host_sin"] (x: REAL): REAL;

PROCEDURE Cos* ["comstime_host_cos"] (x: REAL): REAL;

PROCEDURE ArcTan* ["comstime_host_atan"] (x: REAL): REAL;

END MathLib.
(* vim:set ts=2 sw=2 et: *)
