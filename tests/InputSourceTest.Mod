MODULE InputSourceTest;
  IMPORT Main, MainDebug, Out, UART, Input;
  VAR value: CHAR; ready, other: BOOLEAN;

  PROCEDURE Get(): CHAR;
  BEGIN ready := FALSE
    RETURN value
  END Get;

  PROCEDURE Available(): BOOLEAN;
  BEGIN RETURN ready
  END Available;

  PROCEDURE Other(): CHAR;
  BEGIN other := TRUE
    RETURN 0FFX
  END Other;

BEGIN
  Out.Init(UART.PutCh); Input.Init(Get, Available);
  value := 0X; ready := FALSE; other := FALSE;
  ASSERT(Input.Available() = 0); ready := TRUE;
  ASSERT(Input.Available() = 1); Input.Read(value);
  ASSERT(value = 0X); ASSERT(Input.Available() = 0);
  Input.Init(Other, Available); Input.Read(value);
  ASSERT(other); ASSERT(value = 0FFX);
  ready := TRUE; ASSERT(Input.Available() = 1);
  Out.String("InputSourceTest PASS"); Out.Ln; Main.Abort
END InputSourceTest.
