MODULE MathLib;
CONST
  (* Correctly rounded IEEE-754 binary32 constants. *)
  pi*        = 040490FDBR;
  twoDivPi*  = 03F22F983R;
  fourDivPi* = 03FA2F983R;
  piDivTwo*  = 03FC90FDBR;
  piDivFour* = 03F490FDBR;
  ln2*       = 03F317218R;
  e*         = 0402DF854R;

PROCEDURE Sqrt* ["sqrtf"] (x: REAL): REAL;

PROCEDURE Ln* ["logf"] (x: REAL): REAL;

PROCEDURE Exp* ["expf"] (x: REAL): REAL;

PROCEDURE Sin* ["sinf"] (x: REAL): REAL;

PROCEDURE Cos* ["cosf"] (x: REAL): REAL;

PROCEDURE ArcTan* ["atanf"] (x: REAL): REAL;

END MathLib.
(* vim:set ts=2 sw=2 et: *)
