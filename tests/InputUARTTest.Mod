MODULE InputUARTTest;
  IMPORT Main, MainDebug, Out, Input, UART;
  VAR i: INTEGER; ch: CHAR;
BEGIN
  Out.Init(UART.PutCh); Input.Init(UART.GetCh, UART.Available);
  ASSERT(Input.Available() = 0);
  Out.String("InputUART RX WAIT"); Out.Ln;
  FOR i := 0 TO 255 DO Input.Read(ch); ASSERT(ORD(ch) = i) END;
  ASSERT(Input.Available() = 0);
  Out.String("InputUARTTest PASS"); Out.Ln; Main.Abort
END InputUARTTest.
