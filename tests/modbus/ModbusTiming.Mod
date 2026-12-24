MODULE ModbusTiming;
  IMPORT MB := Modbus, UART;

  CONST read = $010300000001840A$; readMax = $01030000007D85EB$;
    asciiMax = ":01030000007D7F";
  VAR slave: MB.Slave; now, replies, size, lastData: INTEGER;

  PROCEDURE ReadHolding(address, count: INTEGER; VAR data: ARRAY OF BYTE): INTEGER;
    VAR i: INTEGER;
  BEGIN
    ASSERT(address = 0);
    FOR i := 0 TO count - 1 DO MB.PutRegister(data, i, 1234H) END
    RETURN MB.OK
  END ReadHolding;

  PROCEDURE Capture(frame: ARRAY OF BYTE; length: INTEGER);
  BEGIN
    INC(replies); size := length; lastData := frame[length - 3]
  END Capture;

  PROCEDURE Timing(start, baud: INTEGER);
  BEGIN
    ASSERT(MB.Init(slave, 1, MB.RTU, baud, 10, Capture));
    MB.SetHoldingRegisters(slave, ReadHolding, NIL);
    now := start; replies := 0
  END Timing;

  PROCEDURE Feed(frame: ARRAY OF CHAR; charTime, gap: INTEGER);
    VAR i: INTEGER;
  BEGIN
    FOR i := 0 TO 7 DO
      IF i = 3 THEN INC(now, gap) END;
      INC(now, charTime); MB.Feed(slave, frame[i], now)
    END
  END Feed;

  PROCEDURE FeedASCII(frame: ARRAY OF CHAR; start, now: INTEGER);
    VAR i: INTEGER;
  BEGIN
    FOR i := start TO LEN(frame) - 2 DO MB.Feed(slave, frame[i], now) END
  END FeedASCII;

BEGIN
  (*At 10000 baud, one character is 1000 us. Cross the signed counter boundary.*)
  Timing(7FFFF000H, 10000);
  Feed(read, 1000, 1500);
  MB.Poll(slave, now + 4499); ASSERT(replies = 0);
  MB.Poll(slave, now + 4500); ASSERT((replies = 1) & (size = 7));
  INC(now, 5000); Feed(read, 1000, 1501);
  MB.Poll(slave, now + 4500); ASSERT(replies = 1);
  INC(now, 5000); Feed(readMax, 1000, 0);
  MB.Poll(slave, now + 4500); ASSERT((replies = 2) & (size = 255) & (lastData = 34H));

  (*Feed can also detect the boundary when the next frame starts after t3.5.*)
  Timing(0, 10000);
  Feed(read, 1000, 0);
  INC(now, 3500); Feed(read, 1000, 0); ASSERT(replies = 1);
  MB.Poll(slave, now + 4500); ASSERT(replies = 2);

  (*Above 19200 baud, use the fixed t1.5 and t3.5 intervals.*)
  Timing(0, 115200);
  Feed(read, 87, 750);
  MB.Poll(slave, now + 1836); ASSERT(replies = 0);
  MB.Poll(slave, now + 1837); ASSERT(replies = 1);

  ASSERT(MB.Init(slave, 1, MB.ASCII, 9600, 10, Capture));
  MB.SetHoldingRegisters(slave, ReadHolding, NIL);
  replies := 0;
  MB.Feed(slave, ":", 0); MB.Feed(slave, "0", 1000001);
  FeedASCII(asciiMax, 2, 1000001);
  MB.Feed(slave, 0DX, 1000001); MB.Feed(slave, 0AX, 1000001); ASSERT(replies = 0);
  FeedASCII(asciiMax, 0, 2000000);
  MB.Feed(slave, 0DX, 3000000); MB.Feed(slave, 0AX, 4000000);
  ASSERT((replies = 1) & (size = 511));

  UART.PutCh("P"); UART.PutCh("A"); UART.PutCh("S"); UART.PutCh("S"); UART.PutCh(0AX)
END ModbusTiming.
