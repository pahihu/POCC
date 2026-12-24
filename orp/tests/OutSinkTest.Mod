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
  count := 0;
  Out.Field("x", 4, Out.Center); Out.Char("|");
  Out.Field("yz", 6, Out.Center); Out.Char("|");
  Out.Field("long", 2, Out.Center); Out.Char("|");
  Out.Int(Machine.MostNeg, 14); Out.Char("|");
  Out.IntB(Machine.MostNeg, 14, 10); Out.Char("|");
  Out.Int(-12, 5); Out.Char("|"); Out.IntB(-12, 5, 10);
  ASSERT(text = " x  |  yz  |long|   -2147483648|   -2147483648|  -12|  -12");
  count := 0; Out.Field("xy", Out.DefaultWidth, Out.Center);
  ASSERT((count = 80) & (text[38] = " ") & (text[39] = "x") &
         (text[40] = "y") & (text[41] = " ") & (text[79] = " "));
  Out.Init(Other); Out.Char("Z"); ASSERT(second); ASSERT(text[count-1] = "Z");
  count := 0; Out.IntB(Machine.MostPos, 0, 2);
  ASSERT((count = 31) & (text = "1111111111111111111111111111111"));
  count := 0; Out.IntB(Machine.MostNeg, 0, 2);
  ASSERT((count = 33) & (text = "-10000000000000000000000000000000"));
  count := 0; Out.IntB(-255, 5, 16); ASSERT(text = "  -FF");
  Out.Init(UART.PutCh); Out.String("OutSinkTest PASS"); Out.Ln; Main.Abort
END OutSinkTest.
