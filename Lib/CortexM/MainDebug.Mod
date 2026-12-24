MODULE MainDebug;
  IMPORT SYSTEM, Out, UART, Main;

  PROCEDURE CString(p: INTEGER);
    VAR b: BYTE;
  BEGIN
    SYSTEM.GET(p, b);
    WHILE b # 0 DO
      Out.Char(CHR(b)); INC(p); SYSTEM.GET(p, b)
    END
  END CString;

  PROCEDURE ReportError*(why: INTEGER; module: INTEGER; position: INTEGER);
  BEGIN Out.Init(UART.PutCh); Out.Ln;
    Out.String("TRAP in "); CString(module);
    Out.String(" pos "); Out.Int(position, 0);
    Out.String(": "); CString(why); Out.Ln; Main.Abort
  END ReportError;

BEGIN Out.Init(UART.PutCh)
END MainDebug.
(* vim:set ts=2 sw=2 et:*)
