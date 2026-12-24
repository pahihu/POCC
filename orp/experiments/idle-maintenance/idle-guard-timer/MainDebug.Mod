MODULE MainDebug; (*Phu 11.9.26*)
  IMPORT Main, Out;

  PROCEDURE ReportError(trapno, adr, pos: INTEGER);
  BEGIN
    Out.Ln;
    Out.String("TRAP #"); Out.Int(trapno, 0);
    Out.String(" at ");   Out.Hex(adr, 8);
    Out.String(" pos ");  Out.Int(pos, 0);

    Out.String(":  ");
       IF trapno =  0 THEN Out.String("NEW() not supported")
    ELSIF trapno =  1 THEN Out.String("array index out of bounds/unmatched CASE label")
    ELSIF trapno =  2 THEN Out.String("type guard failed")
    ELSIF trapno =  3 THEN Out.String("array/string copy overflow")
    ELSIF trapno =  4 THEN Out.String("NIL pointer")
    ELSIF trapno =  5 THEN Out.String("illegal procedure call")
    ELSIF trapno =  6 THEN Out.String("DIV by zero")
    ELSIF trapno =  7 THEN Out.String("assertion failed")
    ELSIF trapno =  9 THEN Out.String("overflow")
    ELSIF trapno = 15 THEN Out.String("DISPOSE() not supported")
    END
  END ReportError;

BEGIN Main.SetErrorProc(ReportError)
END MainDebug.
(* vim:set ts=2 sw=2 et: *)
