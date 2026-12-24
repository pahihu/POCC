MODULE SSHClientUART;
  (*One trusted UART carries host-provider requests and terminal bytes.
    The provider sends input only when the board polls it.*)
  IMPORT UART, O := COberon, Timers, C := SSHCrypto;
  CONST Magic = 0C7H;
  VAR failed: BOOLEAN; pending: INTEGER;

  PROCEDURE Request(op: CHAR);
  BEGIN UART.Send(Magic); UART.PutCh(op)
  END Request;

  PROCEDURE Byte(): BYTE;
    VAR until: INTEGER; value: BYTE;
  BEGIN
    value := 0;
    IF ~failed THEN
      UART.Send(6); until := Timers.Time()+5000;
      WHILE ~UART.Available() & (Timers.Time()-until < 0) DO O.Delay(1) END;
      IF UART.Available() THEN value := UART.Receive() ELSE failed := TRUE END
    END
    RETURN value
  END Byte;

  PROCEDURE Reply;
  BEGIN IF Byte() # 0 THEN failed := TRUE END
  END Reply;

  PROCEDURE String(VAR text: ARRAY OF CHAR);
    VAR n, i: INTEGER;
  BEGIN
    n := Byte();
    IF n >= LEN(text) THEN failed := TRUE; n := 0 END;
    FOR i := 0 TO n-1 DO text[i] := CHR(Byte()) END;
    text[n] := 0X
  END String;

  PROCEDURE Config*(VAR host, user, password: ARRAY OF CHAR; VAR port: INTEGER;
                    VAR public: C.Bytes32): BOOLEAN;
    VAR high, i: INTEGER;
  BEGIN
    IF ~failed THEN
      Request("C"); Reply; String(host); high := Byte(); port := high*256+Byte();
      String(user); String(password);
      FOR i := 0 TO 31 DO public[i] := Byte() END
    END
    RETURN ~failed
  END Config;

  PROCEDURE CopyConfig*(VAR upload: BOOLEAN; VAR local, remote: ARRAY OF CHAR): BOOLEAN;
    VAR op: INTEGER;
  BEGIN
    IF ~failed THEN
      Request("S"); op := Byte();
      IF (op # 1) & (op # 2) THEN failed := TRUE
      ELSE upload := op = 1; String(local); String(remote)
      END
    END
    RETURN ~failed
  END CopyConfig;

  PROCEDURE Random*(VAR data: C.Bytes32): BOOLEAN;
    VAR i: INTEGER;
  BEGIN
    IF ~failed THEN
      Request("R"); Reply;
      FOR i := 0 TO 31 DO data[i] := Byte() END
    END
    RETURN ~failed
  END Random;

  PROCEDURE Verify*(public, digest: C.Bytes32; signature: ARRAY OF BYTE): BOOLEAN;
    VAR i, valid: INTEGER;
  BEGIN
    valid := 0;
    IF ~failed & (LEN(signature) = 64) THEN
      Request("V");
      FOR i := 0 TO 31 DO UART.Send(public[i]) END;
      FOR i := 0 TO 31 DO UART.Send(digest[i]) END;
      FOR i := 0 TO 63 DO UART.Send(signature[i]) END;
      Reply; valid := Byte()
    END
    RETURN ~failed & (valid = 1)
  END Verify;

  PROCEDURE Available*(): BOOLEAN;
    VAR state, value: INTEGER;
  BEGIN
    IF (pending < 0) & ~failed THEN
      Request("I"); state := Byte(); value := Byte();
      IF state = 1 THEN pending := value
      ELSIF state # 0 THEN pending := 1DH
      END
    END
    RETURN pending >= 0
  END Available;

  PROCEDURE GetCh*(): CHAR;
    VAR ch: CHAR;
  BEGIN ASSERT(pending >= 0); ch := CHR(pending); pending := -1
    RETURN ch
  END GetCh;

  PROCEDURE PutCh*(ch: CHAR);
  BEGIN
    UART.PutCh(ch); IF ORD(ch) = Magic THEN UART.Send(0) END;
    O.Pause
  END PutCh;

  PROCEDURE Finish*(status: INTEGER);
  BEGIN Request("X"); UART.Send(status)
  END Finish;
BEGIN pending := -1; failed := FALSE
END SSHClientUART.
