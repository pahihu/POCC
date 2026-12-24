MODULE RS232; (*Phu 7.10.2025*)
  IMPORT Oberon := COberon, SYSTEM;

  CONST
    data = -56; stat = -52; rdyTx = 1; rdyRx = 0;
    BufLen = 80;

  TYPE
    Buffer = RECORD
      head, tail: INTEGER; (*head reads, tail writes*)
      count: INTEGER;
      buf: ARRAY BufLen OF BYTE
    END ;
  VAR
    tx, rx: Buffer;
    txTask: Oberon.Task;

  PROCEDURE Send(b: BYTE);
    (**send byte, PAUSE when not available*)
    VAR done: BOOLEAN;
  BEGIN done := FALSE;
    REPEAT
      IF SYSTEM.BIT(stat, rdyTx) THEN
        SYSTEM.PUT(data, b);
        done := TRUE
      ELSE
        Oberon.Pause
      END
    UNTIL done
  END Send;

  PROCEDURE Recv(): BYTE;
    (**receives byte, PAUSE when not available*)
    VAR done: BOOLEAN;
        b: BYTE;
  BEGIN done := FALSE;
    REPEAT
      IF SYSTEM.BIT(stat, rdyRx) THEN
        SYSTEM.GET(data, b);
        done := TRUE
      ELSE
        Oberon.Pause
      END ;
    UNTIL done
    RETURN b
  END Recv;

  PROCEDURE TxProc;
    (**send chars from TX buffer, if the buffer is empty, stops*)
    VAR b: BYTE;
  BEGIN
    REPEAT
      (*when full tx.head = tx.tail*)
      IF tx.count # 0 THEN
        b := tx.buf[tx.head];
        (*Log.Ln; Log.String("Send="); Log.Char(CHR(b));*)
        tx.head := (tx.head + 1) MOD BufLen;
        Send(b); DEC(tx.count)
      ELSE
        Oberon.Stop
      END ;
      (*Oberon.Pause*)
    UNTIL FALSE
  END TxProc;

  PROCEDURE RxProc;
    (**receives chars and store in RX buffer*)
  BEGIN
    REPEAT
      IF rx.count # BufLen THEN
        rx.buf[rx.tail] := Recv();
        rx.tail := (rx.tail + 1) MOD BufLen;
        INC(rx.count)
      ELSE
        Oberon.Pause
      END
    UNTIL FALSE
  END RxProc;

  PROCEDURE Available*(): BOOLEAN;
    (*Rx buffer has characters?*)
  BEGIN RETURN rx.count > 0
  END Available;

  PROCEDURE Full*(): BOOLEAN;
    (*Tx buffer full?*)
  BEGIN RETURN tx.count = BufLen
  END Full;

  PROCEDURE PutCh*(ch: CHAR);
    (*Put char into Tx buffer*)
  BEGIN
    IF txTask.state = Oberon.sleep THEN
      Oberon.Wake(txTask)
    END ;
    WHILE Full() DO Oberon.Pause END ;
    (*Log.Ln; Log.String("PutCh="); Log.Char(ch);*)
    tx.buf[tx.tail] := ORD(ch);
    tx.tail := (tx.tail + 1) MOD BufLen;
    INC(tx.count)
  END PutCh;

  PROCEDURE GetCh*(): CHAR;
    (*Get char from Rx buffer*)
    VAR b: BYTE;
  BEGIN WHILE ~Available() DO Oberon.Pause END ;
    b := rx.buf[rx.head];
    rx.head := (rx.head + 1) MOD BufLen;
    DEC(rx.count);
    RETURN CHR(b)
  END GetCh;

  PROCEDURE ResetTx*;
  BEGIN tx.head := 0; tx.tail := 0; tx.count := 0
  END ResetTx;

  PROCEDURE ResetRx*;
  BEGIN rx.head := 0; rx.tail := 0; rx.count := 0
  END ResetRx;

BEGIN
  ResetTx;
  txTask := Oberon.NewTask(TxProc, 0, 100);
  Oberon.Install(txTask); 
END RS232.

(* vim:set ts=2 sw=2 et: *)
