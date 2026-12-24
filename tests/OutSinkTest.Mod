MODULE OutSinkTest;
  IMPORT Main, MainDebug, Out, UART, Machine;
  VAR text: ARRAY 256 OF CHAR; count: INTEGER; second: BOOLEAN;

  PROCEDURE Capture(ch: CHAR);
  BEGIN ASSERT(count < LEN(text)-1); text[count] := ch; INC(count); text[count] := 0X
  END Capture;

  PROCEDURE Other(ch: CHAR);
  BEGIN second := TRUE; Capture(ch)
  END Other;

BEGIN
  count := 0; second := FALSE; text[0] := 0X;
  Out.Init(Capture);
  Out.Char("["); Out.Field("x", 3, Out.Left); Out.Char("|");
  Out.Field("y", 3, Out.Right); Out.Char("|"); Out.Int(123, 5); Out.Char("|");
  Out.Int(Machine.MostNeg, 11); Out.Char("|"); Out.IntB(255, 0, 16); Out.Char("|");
  Out.Hex(-1, 0); Out.String("]"); Out.Ln;
  ASSERT(count = 41);
  ASSERT(text[39] = 0DX); ASSERT(text[40] = 0AX);
  text[39] := 0X;
  ASSERT(text = "[x  |  y|  123|-2147483648|FF|FFFFFFFF]");
  text[39] := 0DX;
  Out.Init(Other); Out.Char("Z"); ASSERT(second); ASSERT(text[count-1] = "Z");
  Out.Init(UART.PutCh); Out.String("OutSinkTest PASS"); Out.Ln; Main.Abort
END OutSinkTest.
