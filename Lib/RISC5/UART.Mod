MODULE UART; (*Phu 30.10.26*)
  IMPORT SYSTEM;

  CONST
    data = -56; stat = -52; rdyTx = 1; rdyRx = 0;

  PROCEDURE* Send*(b: BYTE);
  (* Wait until the UART transmit buffer is empty before sending the
     character ch *)
  BEGIN
    REPEAT UNTIL SYSTEM.BIT(stat, rdyTx);
    SYSTEM.PUT(data, b)
  END Send;

  PROCEDURE* TrySend*(b: BYTE): BOOLEAN;
    VAR ready: BOOLEAN;
  BEGIN ready := SYSTEM.BIT(stat, rdyTx);
    IF ready THEN SYSTEM.PUT(data, b) END
    RETURN ready
  END TrySend;

  PROCEDURE PutCh*(ch: CHAR);
    (*Blocking character sink for Out.Init.*)
  BEGIN Send(ORD(ch))
  END PutCh;

  PROCEDURE Receive*(): BYTE;
    VAR b: BYTE;
  BEGIN REPEAT UNTIL SYSTEM.BIT(stat, rdyRx);
    SYSTEM.GET(data, b);
    RETURN b
  END Receive;

  PROCEDURE GetCh*(): CHAR;
    (*Blocking character source for Input.Init.*)
  BEGIN RETURN CHR(Receive())
  END GetCh;

  PROCEDURE Available*(): BOOLEAN;
  BEGIN RETURN SYSTEM.BIT(stat, rdyRx)
  END Available;

END UART.
(* vim:set ts=2 sw=2 et:*)
