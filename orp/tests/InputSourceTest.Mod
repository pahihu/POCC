MODULE InputSourceTest;
  IMPORT Main, MainDebug, Out, UART, Input;
  VAR value: CHAR; ready, other: BOOLEAN;
    source, echo: ARRAY 64 OF CHAR;
    next, written: INTEGER;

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

  PROCEDURE GetLineChar(): CHAR;
    VAR ch: CHAR;
  BEGIN ch := source[next]; INC(next)
    RETURN ch
  END GetLineChar;

  PROCEDURE Capture(ch: CHAR);
  BEGIN echo[written] := ch; INC(written); echo[written] := 0X
  END Capture;

  PROCEDURE CheckReadLine;
    VAR line: ARRAY 4 OF CHAR; empty: ARRAY 1 OF CHAR;
  BEGIN
    source := $0861627F6309010D0A7778797A080A0A700D0A710A$;
    next := 0; written := 0;
    Input.Init(GetLineChar, Available); Out.Init(Capture);

    Input.ReadLine(line);
    ASSERT((Input.res = Input.done) & (line = $61630900$));
    Input.ReadLine(line);
    ASSERT((Input.res = Input.overflow) & (line = "wxy"));
    Input.ReadLine(empty);
    ASSERT((Input.res = Input.done) & (empty[0] = 0X));
    ASSERT(echo = $616208200863090D0A7778790D0A0D0A00$);

    Input.ReadLine(line);
    ASSERT((Input.res = Input.done) & (line = "p"));
    Input.Init(GetLineChar, Available);
    Input.ReadLine(line);
    ASSERT((Input.res = Input.done) & (line[0] = 0X));
    Input.ReadLine(empty);
    ASSERT((Input.res = Input.overflow) & (empty[0] = 0X));
    Out.Init(UART.PutCh)
  END CheckReadLine;

BEGIN
  Out.Init(UART.PutCh); Input.Init(Get, Available);
  value := 0X; ready := FALSE; other := FALSE;
  ASSERT(Input.Available() = 0); ready := TRUE;
  ASSERT(Input.Available() = 1); Input.Read(value);
  ASSERT(value = 0X); ASSERT(Input.Available() = 0);
  Input.Init(Other, Available); Input.Read(value);
  ASSERT(other); ASSERT(value = 0FFX);
  ready := TRUE; ASSERT(Input.Available() = 1);
  CheckReadLine;
  Out.String("InputSourceTest PASS"); Out.Ln; Main.Abort
END InputSourceTest.
