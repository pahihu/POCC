MODULE MathConst;

  (*Hex REAL literals keep the range-reduction splits exact in ORP.*)
  CONST
    pi*        = 040490FDBR;
    twoDivPi*  = 03F22F983R;
    fourDivPi* = 03FA2F983R;
    piDivTwo*  = 03FC90FDBR;
    piDivFour* = 03F490FDBR;
    ln2*       = 03F317218R;
    e*         = 0402DF854R;

    MinNormal* = 00800000R;
    Ln2Hi* = 3F317200R;
    Ln2Lo* = 35BFBE8ER;

    InvLn2* = 3FB8AA3BR;
    ExpNormalLimit* = -42AEAC4FR;
    ExpFiniteLimit* = 42B17217R;
    TrigLimit* = 1.0E6;

    (* Split pi/2 for range reduction without losing the low bits. *)
    Pi2Part1* = 3FC80000R;
    Pi2Part2* = 3C000000R;
    Pi2Part3* = 39800000R;
    Pi2Part4* = 39700000R;
    Pi2Part5* = 37300000R;
    Pi2Part6* = 34A00000R;
    Pi2Part7* = 32800000R;
    Pi2Part8* = 30885A31R;
END MathConst.
