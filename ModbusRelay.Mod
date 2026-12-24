MODULE ModbusRelay;
  IMPORT M := ModbusMaster, ModbusWire, O := COberon, TCPNet, Timers;

  CONST
    MaxChildren* = 4; MaxDepth* = 12; MaxTargets* = 16;
    NoRoute* = 7; TooLong* = 8;
    TCP = 0; Serial = 1; LineSize = 600;

  TYPE
    UARTOpen* = PROCEDURE (uart, timeout: INTEGER): BOOLEAN;
    UARTClose* = PROCEDURE (uart: INTEGER);
    UARTRead* = PROCEDURE (uart: INTEGER; VAR b: BYTE): BOOLEAN;
    UARTWrite* = PROCEDURE (uart: INTEGER; VAR data: ARRAY OF BYTE;
                            length, timeout: INTEGER): BOOLEAN;
    Child = RECORD
      id, kind, port, next, connection: INTEGER;
      online: BOOLEAN;
      host: ARRAY 64 OF CHAR
    END;
    Target = RECORD
      id, mode, port, unit: INTEGER;
      host: ARRAY 64 OF CHAR
    END;
    Path = ARRAY MaxDepth + 1 OF INTEGER;

  VAR
    id, interval, pingTimeout, openTimeout, childCount, targetCount, defaultMode: INTEGER;
    busy, polling: BOOLEAN;
    children: ARRAY MaxChildren OF Child;
    targets: ARRAY MaxTargets OF Target;
    openUART: UARTOpen; closeUART: UARTClose; readUART: UARTRead; writeUART: UARTWrite;
    tx, rx: ARRAY LineSize OF BYTE;
    txLen, rxLen: INTEGER;

  PROCEDURE Init*(masterID, pingInterval, timeout, connectTimeout, serialMode: INTEGER): BOOLEAN;
    VAR valid: BOOLEAN;
  BEGIN
    valid := (id = 0) & (masterID >= 1) & (masterID <= 255) &
             (pingInterval > 0) & (timeout > 0) & (connectTimeout > 0) &
             ((serialMode = M.RTU) OR (serialMode = M.ASCII));
    IF valid THEN id := masterID; interval := pingInterval; pingTimeout := timeout;
      openTimeout := connectTimeout; defaultMode := serialMode
    END
    RETURN valid
  END Init;

  PROCEDURE SetUART*(open: UARTOpen; close: UARTClose; read: UARTRead; write: UARTWrite);
  BEGIN
    ASSERT(childCount = 0);
    openUART := open; closeUART := close; readUART := read; writeUART := write
  END SetUART;

  PROCEDURE Lookup(childID: INTEGER): INTEGER;
    VAR i: INTEGER;
  BEGIN
    i := 0;
    WHILE (i < childCount) & (children[i].id # childID) DO INC(i) END
    RETURN i
  END Lookup;

  PROCEDURE Add(childID, kind, port: INTEGER; host: ARRAY OF CHAR): BOOLEAN;
    VAR valid: BOOLEAN;
  BEGIN
    valid := (id > 0) & (childCount < MaxChildren) & (childID >= 1) &
             (childID <= 255) & (childID # id) & (Lookup(childID) = childCount);
    IF valid THEN
      children[childCount].id := childID; children[childCount].kind := kind;
      children[childCount].host := host; children[childCount].port := port;
      children[childCount].connection := 0; children[childCount].online := FALSE;
      children[childCount].next := Timers.Time(); INC(childCount)
    END
    RETURN valid
  END Add;

  PROCEDURE HostValid(host: ARRAY OF CHAR): BOOLEAN;
    VAR i: INTEGER;
  BEGIN
    i := 0; WHILE (i < LEN(host)) & (host[i] # 0X) DO INC(i) END
    RETURN (i > 0) & (i < LEN(host)) & (i < 64)
  END HostValid;

  PROCEDURE AddTCP*(childID: INTEGER; host: ARRAY OF CHAR; port: INTEGER): BOOLEAN;
  BEGIN RETURN HostValid(host) & (port > 0) & (port <= 65535) & Add(childID, TCP, port, host)
  END AddTCP;

  PROCEDURE AddUART*(childID, uart: INTEGER): BOOLEAN;
    VAR i: INTEGER; valid: BOOLEAN;
  BEGIN
    valid := (uart >= 0) & (uart <= 255) & (openUART # NIL) & (closeUART # NIL) &
             (readUART # NIL) & (writeUART # NIL);
    i := 0;
    WHILE (i < childCount) & valid DO
      valid := (children[i].kind # Serial) OR (children[i].port # uart); INC(i)
    END
    RETURN valid & Add(childID, Serial, uart, "")
  END AddUART;

  PROCEDURE AddTarget*(tag, mode: INTEGER; host: ARRAY OF CHAR; port, unit: INTEGER): BOOLEAN;
    VAR i: INTEGER; valid: BOOLEAN;
  BEGIN
    i := 0;
    WHILE (i < targetCount) & (targets[i].id # tag) DO INC(i) END;
    valid := (id > 0) & (i = targetCount) & (i < MaxTargets) &
             (tag >= 0) & (tag <= 255) & (unit >= 0);
    IF mode = M.TCP THEN valid := valid & (unit <= 255) & HostValid(host) & (port > 0) & (port <= 65535)
    ELSE valid := valid & ((mode = M.RTU) OR (mode = M.ASCII)) & (unit <= 247)
    END;
    IF valid THEN
      targets[i].id := tag; targets[i].mode := mode; targets[i].port := port;
      targets[i].unit := unit;
      IF mode = M.TCP THEN targets[i].host := host ELSE targets[i].host[0] := 0X END;
      INC(targetCount)
    END
    RETURN valid
  END AddTarget;

  PROCEDURE Byte(VAR out: ARRAY OF BYTE; VAR n: INTEGER; b: INTEGER);
  BEGIN
    IF n < LEN(out) THEN out[n] := b; INC(n)
    ELSE n := LEN(out) + 1
    END
  END Byte;

  PROCEDURE Text(VAR out: ARRAY OF BYTE; VAR n: INTEGER; text: ARRAY OF CHAR);
    VAR i: INTEGER;
  BEGIN
    i := 0;
    WHILE (i < LEN(text)) & (text[i] # 0X) DO Byte(out, n, ORD(text[i])); INC(i) END
  END Text;

  PROCEDURE Decimal(VAR out: ARRAY OF BYTE; VAR n: INTEGER; value: INTEGER);
  BEGIN
    IF value >= 100 THEN Byte(out, n, 48 + value DIV 100) END;
    IF value >= 10 THEN Byte(out, n, 48 + value DIV 10 MOD 10) END;
    Byte(out, n, 48 + value MOD 10)
  END Decimal;

  PROCEDURE EndLine(VAR out: ARRAY OF BYTE; VAR n: INTEGER);
  BEGIN Byte(out, n, 13); Byte(out, n, 10)
  END EndLine;

  PROCEDURE Down(VAR child: Child);
    VAR status: INTEGER;
  BEGIN
    child.online := FALSE;
    IF child.kind = TCP THEN
      IF child.connection # 0 THEN
        status := TCPNet.Close(child.connection, pingTimeout);
        IF (status = TCPNet.OK) OR (status = TCPNet.Invalid) THEN child.connection := 0 END
      END
    ELSIF child.connection # 0 THEN closeUART(child.port); child.connection := 0
    END;
    child.next := Timers.Time() + interval
  END Down;

  PROCEDURE Transact(VAR child: Child; timeout: INTEGER): BOOLEAN;
    VAR deadline, wait, sent, status, count, i: INTEGER;
      part: ARRAY 64 OF BYTE; b: BYTE; ok, done: BOOLEAN;
  BEGIN
    deadline := Timers.Time() + timeout; rxLen := 0; done := FALSE;
    IF child.kind = TCP THEN
      ok := TCPNet.Send(child.connection, tx, txLen, timeout, sent) = TCPNet.OK
    ELSE ok := writeUART(child.port, tx, txLen, timeout)
    END;
    WHILE ok & ~done DO
      wait := deadline - Timers.Time();
      IF wait <= 0 THEN ok := FALSE
      ELSE
        IF child.kind = TCP THEN
          status := TCPNet.Receive(child.connection, part, LEN(part), wait, count);
          ok := status = TCPNet.OK
        ELSE
          count := 0;
          IF readUART(child.port, b) THEN part[0] := b; count := 1 ELSE O.Delay(1) END
        END;
        i := 0;
        WHILE ok & (i < count) DO
          b := part[i]; INC(i);
          IF b = 10 THEN done := TRUE; ok := i = count
          ELSIF (rxLen < LEN(rx)) & ((b = 13) OR ((b >= 32) & (b < 127))) THEN
            rx[rxLen] := b; INC(rxLen)
          ELSE ok := FALSE
          END
        END
      END
    END;
    IF (rxLen > 0) & (rx[rxLen-1] = 13) THEN DEC(rxLen) END
    RETURN ok & done
  END Transact;

  PROCEDURE RXPrefix(a, b: CHAR): BOOLEAN;
  BEGIN RETURN (rxLen >= 2) & (rx[0] = ORD(a)) & (rx[1] = ORD(b))
  END RXPrefix;

  PROCEDURE Pong(expected: INTEGER): BOOLEAN;
    VAR i, n: INTEGER; ok: BOOLEAN;
  BEGIN
    ok := (rxLen >= 6) & (rxLen <= 8) & RXPrefix("P", "O") &
          (rx[2] = ORD("N")) & (rx[3] = ORD("G")) & (rx[4] = 32);
    i := 5; n := 0;
    WHILE ok & (i < rxLen) DO
      ok := (rx[i] >= 48) & (rx[i] <= 57);
      IF ok THEN n := n * 10 + rx[i] - 48 END;
      INC(i)
    END
    RETURN ok & (n = expected)
  END Pong;

  PROCEDURE Poll*;
    (*Call from a coroutine. Work is serialized with the command handler.*)
    VAR i, status: INTEGER; ok: BOOLEAN;
  BEGIN
    IF ~busy & ~polling THEN
      i := 0; busy := TRUE; polling := TRUE;
      WHILE (i < childCount) & (Timers.Time() - children[i].next < 0) DO INC(i) END;
      IF i < childCount THEN
        ok := children[i].online;
        IF ~ok THEN
          IF children[i].connection # 0 THEN Down(children[i]) END;
          IF children[i].connection = 0 THEN
            IF children[i].kind = TCP THEN
              (*Other branches can serve requests while this child is offline.*)
              busy := FALSE;
              status := TCPNet.OpenRelay(children[i].host, children[i].port, openTimeout,
                                         children[i].connection);
              WHILE busy DO O.Delay(1) END;
              busy := TRUE;
              ok := status = TCPNet.OK
            ELSE
              ok := openUART(children[i].port, pingTimeout);
              IF ok THEN children[i].connection := 1 END
            END
          END
        END;
        IF ok THEN
          txLen := 0; Text(tx, txLen, "PING"); EndLine(tx, txLen);
          ok := Transact(children[i], pingTimeout) & Pong(children[i].id)
        END;
        IF ok THEN children[i].online := TRUE; children[i].next := Timers.Time() + interval
        ELSE Down(children[i])
        END
      END;
      busy := FALSE; polling := FALSE
    END
  END Poll;

  PROCEDURE Skip(text: ARRAY OF CHAR; VAR at: INTEGER);
  BEGIN WHILE text[at] = " " DO INC(at) END
  END Skip;

  PROCEDURE Number(text: ARRAY OF CHAR; VAR at: INTEGER): INTEGER;
    VAR value, start: INTEGER;
  BEGIN
    value := 0; start := at;
    WHILE (text[at] >= "0") & (text[at] <= "9") & (value <= 255) DO
      value := value * 10 + ORD(text[at]) - 48; INC(at)
    END;
    IF (at = start) OR (value > 255) THEN value := -1 END
    RETURN value
  END Number;

  PROCEDURE ReadPath(text: ARRAY OF CHAR; VAR at: INTEGER; VAR path: Path;
                     VAR next: INTEGER): INTEGER;
    VAR count, value: INTEGER; done: BOOLEAN;
  BEGIN
    count := 0; done := FALSE; next := 0;
    REPEAT
      value := Number(text, at);
      IF (value < 0) OR (count = LEN(path)) THEN count := 0; done := TRUE
      ELSE
        path[count] := value; INC(count);
        IF text[at] = "." THEN
          INC(at); IF count = 1 THEN next := at END
        ELSE
          done := TRUE;
          IF (text[at] # " ") & (text[at] # 0X) THEN count := 0 END
        END
      END
    UNTIL done
    RETURN count
  END ReadPath;

  PROCEDURE HexPDU(line: ARRAY OF CHAR; at: INTEGER; VAR pdu: M.PDU): INTEGER;
    VAR n, high, low: INTEGER;
  BEGIN
    n := 0;
    WHILE (line[at] # 0X) & (line[at] # " ") & (n >= 0) DO
      high := ModbusWire.Unhex(line[at]); INC(at); low := ModbusWire.Unhex(line[at]);
      IF (n < LEN(pdu)) & (high >= 0) & (low >= 0) THEN
        pdu[n] := 16 * high + low; INC(n); INC(at)
      ELSE n := -1
      END
    END;
    Skip(line, at); IF line[at] # 0X THEN n := -1 END
    RETURN n
  END HexPDU;

  PROCEDURE Local(VAR master: M.Master; tag: INTEGER; line: ARRAY OF CHAR; at, timeout: INTEGER;
                  VAR out: ARRAY OF BYTE; VAR n: INTEGER): INTEGER;
    VAR pdu: M.PDU; i, length, count, status: INTEGER;
  BEGIN
    length := HexPDU(line, at, pdu); status := M.Invalid;
    IF length > 0 THEN
      i := 0; WHILE (i < targetCount) & (targets[i].id # tag) DO INC(i) END;
      IF i = targetCount THEN
        status := M.Exchange(master, defaultMode, "", 0, tag, timeout, pdu, length, count)
      ELSE
        status := M.Exchange(master, targets[i].mode, targets[i].host, targets[i].port,
                             targets[i].unit, timeout, pdu, length, count)
      END;
      IF status = M.OK THEN
        Text(out, n, "OK");
        IF count > 0 THEN Byte(out, n, 32) END;
        FOR i := 0 TO count - 1 DO
          Byte(out, n, ModbusWire.Hex(ASR(pdu[i], 4)));
          Byte(out, n, ModbusWire.Hex(pdu[i] MOD 16))
        END
      END
    END
    RETURN status
  END Local;

  PROCEDURE CopyTail(line: ARRAY OF CHAR; at: INTEGER);
  BEGIN
    WHILE line[at] # 0X DO Byte(tx, txLen, ORD(line[at])); INC(at) END
  END CopyTail;

  PROCEDURE ChildCall(VAR child: Child; timeout: INTEGER): BOOLEAN;
    VAR ok: BOOLEAN;
  BEGIN
    EndLine(tx, txLen); ok := child.online & (timeout > 0) & (txLen <= LEN(tx));
    IF ok THEN
      ok := Transact(child, timeout);
      IF ~ok THEN Down(child) END
    END
    RETURN ok
  END ChildCall;

  PROCEDURE Branch(VAR out: ARRAY OF BYTE; VAR n: INTEGER);
    (*The child lists paths relative to itself. Prefix each with this master.*)
    VAR i: INTEGER;
  BEGIN
    i := 2;
    WHILE i < rxLen DO
      IF rx[i] = 32 THEN
        Byte(out, n, 32); Decimal(out, n, id); Byte(out, n, ORD("."))
      ELSE Byte(out, n, rx[i])
      END;
      INC(i)
    END
  END Branch;

  PROCEDURE Tree(budget, deadline: INTEGER; VAR out: ARRAY OF BYTE; VAR n: INTEGER);
    VAR i, wait: INTEGER; ok: BOOLEAN;
  BEGIN
    Text(out, n, "OK "); Decimal(out, n, id);
    FOR i := 0 TO targetCount - 1 DO
      Byte(out, n, 32); Decimal(out, n, id); Byte(out, n, ORD("."));
      Decimal(out, n, targets[i].id); Byte(out, n, ORD("@"))
    END;
    i := 0;
    WHILE (i < childCount) & (budget > 0) & (n <= LEN(out)) DO
      txLen := 0; Text(tx, txLen, "TREE "); Decimal(tx, txLen, children[i].id);
      Byte(tx, txLen, 32); Decimal(tx, txLen, budget - 1);
      wait := deadline - Timers.Time();
      ok := (wait > 0) & ChildCall(children[i], wait);
      IF ok & (rxLen = 5) & RXPrefix("E", "R") & (rx[4] = 56) THEN
        n := LEN(out) + 1
      ELSIF ok & RXPrefix("O", "K") & (rxLen >= 4) THEN Branch(out, n)
      ELSE
        Byte(out, n, 32); Decimal(out, n, id); Byte(out, n, ORD("."));
        Decimal(out, n, children[i].id); Byte(out, n, ORD("!"))
      END;
      INC(i)
    END
  END Tree;

  PROCEDURE Acquire(deadline: INTEGER): BOOLEAN;
    VAR ok: BOOLEAN;
  BEGIN
    WHILE busy & (Timers.Time() - deadline < 0) DO O.Delay(1) END;
    ok := ~busy & (Timers.Time() - deadline < 0);
    IF ok THEN busy := TRUE END
    RETURN ok
  END Acquire;

  PROCEDURE Handler*(VAR master: M.Master; line: ARRAY OF CHAR;
                     VAR response: ARRAY OF BYTE; timeout: INTEGER): INTEGER;
    VAR at, next, n, count, i, target, status, budget, mode, deadline, wait: INTEGER;
      path: Path; tree, valid: BOOLEAN;
  BEGIN
    n := 0; mode := 0; at := 0; Skip(line, at);
    IF (LEN(line) - at >= 6) &
       (line[at] = "R") & (line[at+1] = "E") & (line[at+2] = "L") &
       (line[at+3] = "A") & (line[at+4] = "Y") & (line[at+5] = " ") THEN mode := 1; INC(at, 6)
    ELSIF (LEN(line) - at >= 5) &
       (line[at] = "T") & (line[at+1] = "R") & (line[at+2] = "E") &
       (line[at+3] = "E") & (line[at+4] = " ") THEN mode := 2; INC(at, 5)
    ELSIF (LEN(line) - at >= 5) & (line[at] = "P") & (line[at+1] = "I") &
       (line[at+2] = "N") & (line[at+3] = "G") & (line[at+4] = 0X) THEN mode := 3
    END;
    IF mode # 0 THEN
      status := M.Invalid; deadline := Timers.Time() + timeout;
      IF id = 0 THEN status := M.Unavailable
      ELSIF mode = 3 THEN Text(response, n, "PONG "); Decimal(response, n, id); status := M.OK
      ELSIF ~Acquire(deadline) THEN status := M.Timeout
      ELSE
        wait := deadline - Timers.Time();
        tree := mode = 2; Skip(line, at);
        count := ReadPath(line, at, path, next); Skip(line, at); budget := MaxDepth - 1;
        IF tree & (line[at] # 0X) THEN budget := Number(line, at); Skip(line, at) END;
        valid := (count > 0) & (tree OR (count > 1)) &
                 (~tree OR ((line[at] = 0X) & (budget >= 0) & (budget < MaxDepth) & (count <= MaxDepth)));
        IF valid THEN
          FOR i := 0 TO count - 1 DO
            IF (path[i] = 0) & (tree OR (i < count - 1)) THEN valid := FALSE END
          END
        END;
        IF valid THEN
          IF wait <= 0 THEN status := M.Timeout
          ELSIF path[0] # id THEN status := NoRoute
          ELSIF tree & (count = 1) THEN Tree(budget, deadline, response, n); status := M.OK
          ELSIF ~tree & (count = 2) THEN status := Local(master, path[1], line, at, wait, response, n)
          ELSE
            target := Lookup(path[1]); status := NoRoute;
            IF (target < childCount) & children[target].online THEN
              txLen := 0;
              IF tree THEN
                Text(tx, txLen, "TREE ");
                WHILE (line[next] # " ") & (line[next] # 0X) DO
                  Byte(tx, txLen, ORD(line[next])); INC(next)
                END;
                Byte(tx, txLen, 32); Decimal(tx, txLen, budget)
              ELSE Text(tx, txLen, "RELAY "); CopyTail(line, next)
              END;
              IF ChildCall(children[target], wait) THEN
                IF tree & RXPrefix("O", "K") THEN Text(response, n, "OK"); Branch(response, n)
                ELSE FOR i := 0 TO rxLen - 1 DO Byte(response, n, rx[i]) END
                END;
                status := M.OK
              ELSE status := M.Transport
              END
            END
          END
        END;
        busy := FALSE
      END;
      IF n > LEN(response) - 2 THEN status := TooLong END;
      IF status # M.OK THEN
        n := 0; Text(response, n, "ERR "); Decimal(response, n, status)
      END;
      EndLine(response, n)
    END
    RETURN n
  END Handler;

BEGIN id := 0; childCount := 0; targetCount := 0; busy := FALSE; polling := FALSE;
  openUART := NIL; closeUART := NIL; readUART := NIL; writeUART := NIL
END ModbusRelay.
