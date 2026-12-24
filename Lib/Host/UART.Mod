MODULE UART;
  PROCEDURE Send* ["pocc_host_putchar"](b: BYTE);
  PROCEDURE Receive* ["pocc_host_getchar"](): BYTE;
  PROCEDURE Available* ["pocc_host_input_ready"](): BOOLEAN;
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
