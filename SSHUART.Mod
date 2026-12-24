MODULE SSHUART;
  (*Dedicated trusted UART connected to ssh_host.py or an equivalent provider.*)
  IMPORT UART, O := COberon, Timers, C := SSHCrypto;
  VAR failed: BOOLEAN;

  PROCEDURE Request(op: CHAR);
  BEGIN UART.Send(0C7H); UART.Send(ORD(op))
  END Request;

  PROCEDURE Receive(VAR data: ARRAY OF BYTE; n: INTEGER): BOOLEAN;
    VAR i, expire: INTEGER; ready: BOOLEAN;
  BEGIN
    expire := Timers.Time()+5000; i := -1;
    WHILE (i < n) & ~failed DO
      UART.Send(6); (*One host byte per ACK also works with a one-byte RX register.*)
      ready := UART.Available();
      WHILE ~ready & (Timers.Time()-expire < 0) DO
        O.Delay(1); ready := UART.Available()
      END;
      IF ~ready THEN failed := TRUE
      ELSIF i < 0 THEN failed := UART.Receive() # 0
      ELSE data[i] := UART.Receive()
      END;
      INC(i)
    END
    RETURN ~failed
  END Receive;

  PROCEDURE HostKey*(VAR key: C.Bytes32): BOOLEAN;
    VAR good: BOOLEAN;
  BEGIN good := FALSE;
    IF ~failed THEN Request("K"); good := Receive(key, 32) END
    RETURN good
  END HostKey;

  PROCEDURE Random*(VAR bytes: C.Bytes32): BOOLEAN;
    VAR good: BOOLEAN;
  BEGIN good := FALSE;
    IF ~failed THEN Request("R"); good := Receive(bytes, 32) END
    RETURN good
  END Random;

  PROCEDURE Sign*(hash: C.Bytes32; VAR signature: ARRAY OF BYTE): BOOLEAN;
    VAR i: INTEGER; good: BOOLEAN;
  BEGIN ASSERT(LEN(signature) = 64); good := FALSE;
    IF ~failed THEN
      Request("S"); FOR i := 0 TO 31 DO UART.Send(hash[i]) END;
      good := Receive(signature, 64)
    END
    RETURN good
  END Sign;
BEGIN failed := FALSE
END SSHUART.
