MODULE MathLib;

CONST
  (* Exact binary32 values, also representable in a binary64 REAL. *)
  pi*        = 3.1415927410125732421875;
  twoDivPi*  = 0.636619746685028076171875;
  fourDivPi* = 1.27323949337005615234375;
  piDivTwo*  = 1.57079637050628662109375;
  piDivFour* = 0.785398185253143310546875;
  ln2*       = 0.693147182464599609375;
  e*         = 2.71828174591064453125;

PROCEDURE Sqrt* ["comstime_host_sqrtf"] (x: REAL): REAL;

PROCEDURE Ln* ["comstime_host_logf"] (x: REAL): REAL;

PROCEDURE Exp* ["comstime_host_expf"] (x: REAL): REAL;

PROCEDURE Sin* ["comstime_host_sinf"] (x: REAL): REAL;

PROCEDURE Cos* ["comstime_host_cosf"] (x: REAL): REAL;

PROCEDURE ArcTan* ["comstime_host_atanf"] (x: REAL): REAL;

END MathLib.
(* vim:set ts=2 sw=2 et: *)
