MODULE RS232; (*Coroutine-aware console UART*)
  IMPORT Oberon := COberon, SYSTEM;

  CONST
    data = -56; stat = -52; rdyTx = 1; rdyRx = 0;
    BufLen = 80;

  TYPE
    Buffer = RECORD
      head, tail: INTEGER; (*head reads, tail writes*)
      count: INTEGER;
      buf: ARRAY BufLen OF BYTE
    END;
  VAR tx, rx: Buffer;
    txTask: Oberon.Task;
    txTaskStack: ARRAY 256 OF BYTE;
    txTaskDesc: Oberon.TaskDesc;

  PROCEDURE WaitUART;
    (*A polling HiPri task must let LoPri work run while hardware is busy.*)
  BEGIN
    IF Oberon.CurTask.pri = Oberon.HiPri THEN Oberon.Delay(1)
    ELSE Oberon.Pause END
  END WaitUART;

  PROCEDURE PollTx;
    (*No scheduling point between testing readiness and committing the byte.
      There is no byte held outside the ring while a coroutine is suspended.*)
  BEGIN
    IF (tx.count > 0) & SYSTEM.BIT(stat, rdyTx) THEN
      SYSTEM.PUT(data, tx.buf[tx.head]);
      tx.head := (tx.head + 1) MOD BufLen; DEC(tx.count)
    END
  END PollTx;

  PROCEDURE PollRx;
    (*Callers service RX directly, including HiPri tasks. No extra task stack.*)
    VAR b: BYTE;
  BEGIN
    WHILE (rx.count < BufLen) & SYSTEM.BIT(stat, rdyRx) DO
      SYSTEM.GET(data, b); rx.buf[rx.tail] := b;
      rx.tail := (rx.tail + 1) MOD BufLen; INC(rx.count)
    END
  END PollRx;

  PROCEDURE TxProc;
  BEGIN
    REPEAT
      IF tx.count = 0 THEN Oberon.Stop
      ELSE PollTx; IF tx.count > 0 THEN Oberon.Pause END
      END
    UNTIL FALSE
  END TxProc;

  PROCEDURE Available*(): BOOLEAN;
  BEGIN PollRx
    RETURN rx.count > 0
  END Available;

  PROCEDURE Full*(): BOOLEAN;
  BEGIN RETURN tx.count = BufLen
  END Full;

  PROCEDURE Flush*;
    (*Drain in the caller as well as the worker: a HiPri caller must never
      depend on a LoPri worker being scheduled.*)
  BEGIN ASSERT(Oberon.CurTask # NIL);
    WHILE tx.count > 0 DO
      PollTx; IF tx.count > 0 THEN WaitUART END
    END
  END Flush;

  PROCEDURE PutCh*(ch: CHAR);
  BEGIN ASSERT(Oberon.CurTask # NIL);
    WHILE Full() DO
      PollTx; IF Full() THEN WaitUART END
    END;
    tx.buf[tx.tail] := ORD(ch);
    tx.tail := (tx.tail + 1) MOD BufLen; INC(tx.count);
    (*Publish data before waking the sleeping transmitter.*)
    IF txTask.state = Oberon.sleep THEN Oberon.Wake(txTask) END
  END PutCh;

  PROCEDURE GetCh*(): CHAR;
    VAR b: BYTE;
  BEGIN ASSERT(Oberon.CurTask # NIL);
    REPEAT PollRx; IF rx.count = 0 THEN WaitUART END UNTIL rx.count > 0;
    b := rx.buf[rx.head];
    rx.head := (rx.head + 1) MOD BufLen; DEC(rx.count)
    RETURN CHR(b)
  END GetCh;

  PROCEDURE ResetTx*;
    (*Discard queued bytes. A byte already accepted by the UART is unchanged.*)
  BEGIN tx.head := 0; tx.tail := 0; tx.count := 0
  END ResetTx;

  PROCEDURE ResetRx*;
    (*Discard the software buffer; leave unread UART input available.*)
  BEGIN rx.head := 0; rx.tail := 0; rx.count := 0
  END ResetRx;

BEGIN
  ResetTx; ResetRx;
  txTask := Oberon.NewTask(txTaskDesc, TxProc, 0, 100);
  Oberon.InstallLo(txTask, txTaskStack)
END RS232.
