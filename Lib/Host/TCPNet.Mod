MODULE TCPNet;
  IMPORT O := COberon, Timers;
  CONST
    OK* = 0; Invalid* = 1; NotReady* = 2; NoSlot* = 3; Busy* = 4;
    Timeout* = 5; ATError* = 6; Closed* = 7; Overflow* = 8;
    Protocol* = 9; Disconnected* = 10;
    MaxLinks* = 5; BufferSize* = 512; MaxRequests* = 8; SendSize* = 1460;
  TYPE Connection* = INTEGER;
    Slot = RECORD
      handle: Connection;
      reading, writing, incoming: BOOLEAN
    END;
  VAR slots: ARRAY MaxLinks OF Slot;
    generation: INTEGER; ready, listening, accepting: BOOLEAN;

  PROCEDURE NativeInit ["host_net_init"](): BOOLEAN;
  PROCEDURE NativeListen ["host_tcp_listen"](port: INTEGER; localOnly: BOOLEAN): BOOLEAN;
  PROCEDURE NativeStop ["host_tcp_stop"];
  PROCEDURE NativeAccept ["host_tcp_accept"](): INTEGER;
  PROCEDURE NativeAvailable ["host_tcp_available"](id: INTEGER): BOOLEAN;
  PROCEDURE NativeStart ["host_tcp_start"](id: INTEGER; host: ARRAY OF CHAR; port: INTEGER): BOOLEAN;
  PROCEDURE NativePoll ["host_tcp_poll"](id: INTEGER): INTEGER;
  PROCEDURE NativeClose ["host_tcp_close"](id: INTEGER);
  PROCEDURE NativeReady ["host_tcp_ready"](id: INTEGER): BOOLEAN;
  PROCEDURE NativeWrite ["host_tcp_write"](id: INTEGER; data: ARRAY OF BYTE; off, count: INTEGER): INTEGER;
  PROCEDURE NativeRead ["host_tcp_read"](id: INTEGER; VAR data: ARRAY OF BYTE; count: INTEGER): INTEGER;

  PROCEDURE Wait;
  BEGIN IF O.CurTask = NIL THEN Timers.MSecDelay(1) ELSE O.Delay(1) END
  END Wait;

  PROCEDURE Reserve(id: INTEGER; incoming: BOOLEAN): Connection;
  BEGIN
    INC(generation, MaxLinks);
    slots[id].handle := generation + id; slots[id].incoming := incoming;
    slots[id].reading := FALSE; slots[id].writing := FALSE
    RETURN slots[id].handle
  END Reserve;

  PROCEDURE Release(id: INTEGER);
  BEGIN NativeClose(id); slots[id].handle := 0
  END Release;

  PROCEDURE Init*(timeout: INTEGER): INTEGER;
    VAR result: INTEGER;
  BEGIN result := Invalid;
    IF timeout > 0 THEN
      ready := NativeInit();
      IF ready THEN result := OK ELSE result := Disconnected END
    END
    RETURN result
  END Init;

  PROCEDURE Join*(ssid, password: ARRAY OF CHAR; timeout: INTEGER): INTEGER;
    VAR result: INTEGER;
  BEGIN
    IF timeout <= 0 THEN result := Invalid ELSIF ~ready THEN result := NotReady ELSE result := OK END
    RETURN result
  END Join;

  PROCEDURE ListenOn(port, timeout: INTEGER; localOnly: BOOLEAN): INTEGER;
    VAR i, result: INTEGER;
  BEGIN result := OK;
    IF (port < 0) OR (port > 65535) OR (timeout <= 0) THEN result := Invalid
    ELSIF ~ready THEN result := NotReady
    ELSIF port = 0 THEN
      IF accepting THEN result := Busy
      ELSE
        NativeStop; listening := FALSE;
        FOR i := 0 TO MaxLinks - 1 DO
          IF (slots[i].handle # 0) & slots[i].incoming THEN slots[i].handle := 0 END
        END
      END
    ELSIF listening THEN result := Busy
    ELSIF NativeListen(port, localOnly) THEN listening := TRUE
    ELSE result := ATError
    END
    RETURN result
  END ListenOn;

  PROCEDURE Listen*(port, timeout: INTEGER): INTEGER;
  BEGIN RETURN ListenOn(port, timeout, FALSE)
  END Listen;

  PROCEDURE ListenLocal*(port, timeout: INTEGER): INTEGER;
  BEGIN RETURN ListenOn(port, timeout, TRUE)
  END ListenLocal;

  PROCEDURE ListenBuffered*(port, timeout: INTEGER; VAR storage: ARRAY OF BYTE): INTEGER;
    VAR result: INTEGER;
  BEGIN result := Invalid;
    IF (port > 0) & (LEN(storage) >= BufferSize) THEN result := Listen(port, timeout) END
    RETURN result
  END ListenBuffered;

  PROCEDURE Accept*(timeout: INTEGER; VAR c: Connection): INTEGER;
    VAR id, start, result: INTEGER;
  BEGIN c := 0;
    IF timeout < 0 THEN result := Invalid ELSIF ~listening THEN result := NotReady
    ELSIF accepting THEN result := Busy
    ELSE
      accepting := TRUE; start := Timers.Time();
      REPEAT
        id := NativeAccept();
        IF (id < 0) & ((timeout = 0) OR (Timers.Time() - start < timeout)) THEN Wait END
      UNTIL (id >= 0) OR ((timeout # 0) & (Timers.Time() - start >= timeout));
      accepting := FALSE;
      IF id < 0 THEN result := Timeout ELSE c := Reserve(id, TRUE); result := OK END
    END
    RETURN result
  END Accept;

  PROCEDURE Open*(host: ARRAY OF CHAR; port, timeout: INTEGER; VAR c: Connection): INTEGER;
    VAR id, start, status, result: INTEGER; handle: Connection;
  BEGIN c := 0;
    IF (port < 1) OR (port > 65535) OR (timeout <= 0) THEN result := Invalid
    ELSIF ~ready THEN result := NotReady
    ELSE
      id := 0;
      WHILE (id < MaxLinks) & ((slots[id].handle # 0) OR ~NativeAvailable(id)) DO INC(id) END;
      IF id = MaxLinks THEN result := NoSlot
      ELSE
        handle := Reserve(id, FALSE);
        IF ~NativeStart(id, host, port) THEN Release(id); result := ATError
        ELSE
          start := Timers.Time();
          REPEAT
            status := NativePoll(id);
            IF (status = 0) & (Timers.Time() - start < timeout) THEN Wait END
          UNTIL (slots[id].handle # handle) OR (status # 0) OR (Timers.Time() - start >= timeout);
          IF slots[id].handle # handle THEN result := Closed
          ELSIF status > 0 THEN c := handle; result := OK
          ELSE
            Release(id);
            IF status < 0 THEN result := ATError ELSE result := Timeout END
          END
        END
      END
    END
    RETURN result
  END Open;

  PROCEDURE OpenRelay*(host: ARRAY OF CHAR; port, timeout: INTEGER; VAR c: Connection): INTEGER;
  BEGIN RETURN Open(host, port, timeout, c)
  END OpenRelay;

  PROCEDURE Index(c: Connection): INTEGER;
    VAR id: INTEGER;
  BEGIN id := c MOD MaxLinks;
    IF (c <= 0) OR (slots[id].handle # c) THEN id := -1 END
    RETURN id
  END Index;

  PROCEDURE AttachReceiveBuffer*(c: Connection; VAR storage: ARRAY OF BYTE): INTEGER;
    VAR result: INTEGER;
  BEGIN
    IF (Index(c) < 0) OR (LEN(storage) < BufferSize) THEN result := Invalid ELSE result := OK END
    RETURN result
  END AttachReceiveBuffer;

  PROCEDURE Close*(c: Connection; timeout: INTEGER): INTEGER;
    VAR id, result: INTEGER;
  BEGIN id := Index(c);
    IF (id < 0) OR (timeout <= 0) THEN result := Invalid
    ELSE Release(id); result := OK END
    RETURN result
  END Close;

  PROCEDURE Send*(c: Connection; VAR data: ARRAY OF BYTE; length, timeout: INTEGER; VAR count: INTEGER): INTEGER;
    VAR id, n, start, result: INTEGER;
  BEGIN
    count := 0; id := Index(c);
    IF (id < 0) OR (length < 0) OR (length > LEN(data)) OR (timeout <= 0) THEN result := Invalid
    ELSIF slots[id].writing THEN result := Busy
    ELSE
      slots[id].writing := TRUE; start := Timers.Time(); result := OK;
      WHILE (count < length) & (result = OK) DO
        n := NativeWrite(id, data, count, length - count);
        IF n < 0 THEN result := Closed
        ELSIF n > 0 THEN INC(count, n)
        ELSIF Timers.Time() - start >= timeout THEN result := Timeout
        ELSE Wait; IF slots[id].handle # c THEN result := Closed END
        END
      END;
      IF slots[id].handle = c THEN slots[id].writing := FALSE END
    END
    RETURN result
  END Send;

  PROCEDURE HasInput*(c: Connection): BOOLEAN;
    VAR id: INTEGER;
  BEGIN id := Index(c)
    RETURN (id < 0) OR NativeReady(id)
  END HasInput;

  PROCEDURE Receive*(c: Connection; VAR data: ARRAY OF BYTE; maximum, timeout: INTEGER; VAR count: INTEGER): INTEGER;
    VAR id, n, start, result: INTEGER;
  BEGIN count := 0; id := Index(c);
    IF (id < 0) OR (maximum < 1) OR (maximum > LEN(data)) OR (timeout < 0) THEN result := Invalid
    ELSIF slots[id].reading THEN result := Busy
    ELSE
      slots[id].reading := TRUE; start := Timers.Time(); result := OK;
      REPEAT
        n := NativeRead(id, data, maximum);
        IF n < 0 THEN result := Closed
        ELSIF n > 0 THEN count := n
        ELSIF (timeout # 0) & (Timers.Time() - start >= timeout) THEN result := Timeout
        ELSE Wait; IF slots[id].handle # c THEN result := Closed END
        END
      UNTIL (count > 0) OR (result # OK);
      IF slots[id].handle = c THEN slots[id].reading := FALSE END
    END
    RETURN result
  END Receive;

  PROCEDURE Recover*(timeout: INTEGER): INTEGER;
    VAR i, result: INTEGER;
  BEGIN
    IF timeout <= 0 THEN result := Invalid ELSIF accepting THEN result := Busy
    ELSE
      NativeStop; listening := FALSE;
      FOR i := 0 TO MaxLinks - 1 DO Release(i) END;
      result := Init(timeout)
    END
    RETURN result
  END Recover;

  PROCEDURE Status*(): INTEGER;
    VAR result: INTEGER;
  BEGIN IF ready THEN result := OK ELSE result := NotReady END
    RETURN result
  END Status;
END TCPNet.
