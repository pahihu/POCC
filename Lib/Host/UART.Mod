MODULE UART;
  PROCEDURE Send* ["comstime_host_putchar"](b: BYTE);
  PROCEDURE Receive* ["comstime_host_getchar"](): BYTE;
  PROCEDURE Available* ["comstime_host_input_ready"](): BOOLEAN;
  PROCEDURE TrySend*(b: BYTE): BOOLEAN;
  BEGIN Send(b)
    RETURN TRUE
  END TrySend;
  PROCEDURE PutCh*(ch: CHAR);
  BEGIN Send(ORD(ch))
  END PutCh;
  PROCEDURE GetCh*(): CHAR;
  BEGIN RETURN CHR(Receive())
  END GetCh;
END UART.
