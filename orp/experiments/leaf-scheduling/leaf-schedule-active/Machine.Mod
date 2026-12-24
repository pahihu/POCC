MODULE Machine;
  IMPORT SYSTEM;

  CONST
    WordSize* = SYSTEM.SIZE(INTEGER);
    BitsPerWord* = 8 * WordSize;
    MSB* = BitsPerWord - 1;
    MostNeg* = LSL(1, BitsPerWord - 1);
    MostPos* = -(MostNeg + 1);

END Machine.
(* vim:set ts=2 sw=2 et: *)
