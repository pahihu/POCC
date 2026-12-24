MODULE UART;
  IMPORT SYSTEM;

  CONST TX = 0E0000000H; RX = 0E0000004H; Status = 0E0000008H;

  PROCEDURE Send*(b: BYTE);
    VAR word: INTEGER;
  BEGIN word := b; SYSTEM.PUT(TX, word)
  END Send;

  PROCEDURE TrySend*(b: BYTE): BOOLEAN;
  BEGIN Send(b)
    RETURN TRUE
  END TrySend;

  PROCEDURE PutCh*(ch: CHAR);
  BEGIN Send(ORD(ch))
  END PutCh;

  PROCEDURE Available*(): BOOLEAN;
    VAR word: INTEGER;
  BEGIN SYSTEM.GET(Status, word)
    RETURN word # 0
  END Available;

  PROCEDURE Receive*(): BYTE;
    VAR word: INTEGER; b: BYTE;
  BEGIN REPEAT UNTIL Available();
    SYSTEM.GET(RX, word); b := word
    RETURN b
  END Receive;

  PROCEDURE GetCh*(): CHAR;
  BEGIN RETURN CHR(Receive())
  END GetCh;
END UART.
