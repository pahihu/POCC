MODULE Machine;
  IMPORT SYSTEM;

  CONST
    WordSize* = SYSTEM.SIZE(INTEGER);
    BitsPerWord* = 8 * WordSize;
    IntegerDigits* = 1 + (BitsPerWord - 1) * 3 DIV 10; (* 10 or 19 digits, excluding the sign. *)
    MSB* = BitsPerWord - 1;
    MostNeg* = LSL(1, BitsPerWord - 1);
    MostPos* = -(MostNeg + 1);
    RecordOverhead* = 8; (* RISC5 heap header included in ORP /h descriptor sizes. *)

    RealSize* = SYSTEM.SIZE(REAL);
    DoubleReal = RealSize DIV 8;
    RealFractionBits* = 23 + 29 * DoubleReal;
    RealExponentBits = 8 + 3 * DoubleReal;
    RealFractionBase* = LSL(1, RealFractionBits);
    RealSpecialExponent* = LSL(1, RealExponentBits) - 1;
    RealExponentBias* = RealSpecialExponent DIV 2;
    RealMaxPlaces* = RealExponentBias + RealFractionBits - 1;
    (* Bounds for exact decimal conversion, including a rounding carry. *)
    RealDecimalDigits* = 113 + 655 * DoubleReal;
    RealMaxIntegerDigits = 39 + 270 * DoubleReal;
    RealTextSize* = 3 + RealMaxIntegerDigits + RealMaxPlaces;

END Machine.
(* vim:set ts=2 sw=2 et: *)
