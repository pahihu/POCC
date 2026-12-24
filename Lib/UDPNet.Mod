MODULE UDPNet;
  (*One IPv4 endpoint on the ESP-AT UART. The periodic worker owns RX.*)
  IMPORT O := COberon, Timers, TCPUART;

  CONST
    OK* = 0; Invalid* = 1; NotReady* = 2; Busy* = 4; Timeout* = 5;
    ATError* = 6; Closed* = 7; Protocol* = 9; Disconnected* = 10;
    WouldBlock* = 11; Truncated* = 12;
    MaxDatagram* = 1460; QueueSize* = 2;
    Pending = -1; WaitOK = 1; WaitPrompt = 2; WaitSend = 3;

  TYPE
    Host* = ARRAY 16 OF CHAR;
    Packet = RECORD
      host: Host; port, length: INTEGER;
      data: ARRAY MaxDatagram OF BYTE
    END;

  VAR
    queue: ARRAY QueueSize OF Packet;
    head, queued, slot, remaining, offset: INTEGER;
    dropped*: INTEGER;
    line: ARRAY 256 OF CHAR;
    used: INTEGER;
    command: ARRAY 256 OF CHAR;
    commandLength, reply, expect, deadline, fault: INTEGER;
    ready, busy, bound, binding: BOOLEAN;
    worker: O.Task;
    descriptor: O.TaskDesc;
    stack: ARRAY 512 * O.StackScale OF BYTE;

  PROCEDURE ClearQueue;
  BEGIN head := 0; queued := 0; slot := -1
  END ClearQueue;

  PROCEDURE Fail(result: INTEGER);
  BEGIN
    fault := result; ready := FALSE; bound := FALSE; ClearQueue
  END Fail;

  PROCEDURE Number(text: ARRAY OF CHAR; VAR at: INTEGER; limit: INTEGER): INTEGER;
    VAR n, start: INTEGER;
  BEGIN
    start := at; n := 0;
    WHILE (at < limit) & (text[at] >= "0") & (text[at] <= "9") & (n <= 65535) DO
      n := n * 10 + ORD(text[at]) - ORD("0"); INC(at)
    END;
    IF (at = start) OR (n > 65535) THEN n := -1 END
    RETURN n
  END Number;

  PROCEDURE IPv4(text: ARRAY OF CHAR; VAR at: INTEGER; limit: INTEGER): BOOLEAN;
    VAR i, start, octet: INTEGER; valid: BOOLEAN;
  BEGIN
    i := 0; valid := TRUE;
    WHILE (i < 4) & valid DO
      IF i > 0 THEN valid := (at < limit) & (text[at] = "."); INC(at) END;
      IF valid THEN
        start := at; octet := Number(text, at, limit);
        valid := (octet >= 0) & (octet <= 255) & (at - start <= 3) &
                 ((at - start = 1) OR (text[start] # "0"))
      END;
      INC(i)
    END
    RETURN valid
  END IPv4;

  PROCEDURE Header;
    VAR at, n, first, last, port, i: INTEGER;
      valid, quoted: BOOLEAN;
  BEGIN
    at := 7; n := Number(line, at, used);
    valid := (n >= 0) & (at < used) & (line[at] = ",") &
             (line[5] >= "0") & (line[5] <= "4") & (line[6] = ",");
    port := 0; first := 0; last := 0;
    IF valid THEN
      INC(at); quoted := (at < used) & (line[at] = 22X);
      IF quoted THEN INC(at) END;
      first := at; valid := IPv4(line, at, used); last := at;
      IF valid & quoted THEN valid := (at < used) & (line[at] = 22X); INC(at) END;
      IF valid & (at < used) & (line[at] = ",") THEN
        INC(at); port := Number(line, at, used)
      END;
      valid := valid & (port > 0) & (at = used)
    END;
    IF valid THEN
      remaining := n; offset := 0; slot := -1;
      IF (bound OR binding) & (line[5] = "0") THEN
        IF (n <= MaxDatagram) & (queued < QueueSize) THEN
          slot := (head + queued) MOD QueueSize;
          FOR i := first TO last - 1 DO queue[slot].host[i - first] := line[i] END;
          queue[slot].host[last - first] := 0X; queue[slot].port := port;
          queue[slot].length := n;
          IF n = 0 THEN INC(queued); slot := -1 END
        ELSE INC(dropped)
        END
      END
    ELSE Fail(Protocol)
    END;
    used := 0
  END Header;

  PROCEDURE Line;
  BEGIN
    line[used] := 0X;
    IF line = "0,CLOSED" THEN bound := FALSE; ClearQueue
    ELSIF line = "ready" THEN Fail(Disconnected)
    ELSIF line = "WIFI DISCONNECT" THEN
      IF bound OR binding THEN Fail(Disconnected) END
    ELSIF reply = Pending THEN
      IF (line = "ERROR") OR (line = "FAIL") OR (line = "SEND FAIL") OR
         (line = "busy p...") OR (line = "busy s...") THEN reply := ATError
      ELSIF ((expect = WaitOK) & (line = "OK")) OR
            ((expect = WaitSend) & (line = "SEND OK")) THEN reply := OK
      END
    END;
    used := 0
  END Line;

  PROCEDURE Service;
    VAR budget: INTEGER; b: BYTE; available: BOOLEAN;
  BEGIN
    budget := 256; available := TRUE;
    WHILE (budget > 0) & (fault = OK) & available DO
      available := TCPUART.Read(b);
      IF available THEN
        IF remaining > 0 THEN
          IF slot >= 0 THEN queue[slot].data[offset] := b; INC(offset) END;
          DEC(remaining);
          IF (remaining = 0) & (slot >= 0) THEN INC(queued); slot := -1 END
        ELSIF (b = 3EH) & (used = 0) & (expect = WaitPrompt) & (reply = Pending) THEN
          reply := OK
        ELSIF (b = 20H) & (used = 0) THEN (*space after prompt*)
        ELSIF b = 0AH THEN Line
        ELSIF b # 0DH THEN
          IF (b = 3AH) & (used >= 7) & (line[0] = "+") & (line[1] = "I") &
              (line[2] = "P") & (line[3] = "D") & (line[4] = ",") THEN Header
          ELSIF used < LEN(line) - 1 THEN line[used] := CHR(b); INC(used)
          ELSE Fail(Protocol)
          END
        END;
        DEC(budget)
      END
    END
  END Service;

  PROCEDURE Add(text: ARRAY OF CHAR);
    VAR i: INTEGER;
  BEGIN
    i := 0;
    WHILE (i < LEN(text)) & (text[i] # 0X) DO
      command[commandLength] := text[i]; INC(i); INC(commandLength)
    END
  END Add;

  PROCEDURE AddNumber(n: INTEGER);
    VAR digits: ARRAY 5 OF CHAR; count: INTEGER;
  BEGIN
    count := 0;
    REPEAT
      digits[count] := CHR(ORD("0") + n MOD 10); INC(count); n := n DIV 10
    UNTIL n = 0;
    WHILE count > 0 DO
      DEC(count); command[commandLength] := digits[count]; INC(commandLength)
    END
  END AddNumber;

  PROCEDURE Quote(text: ARRAY OF CHAR; maximum: INTEGER): BOOLEAN;
    VAR i: INTEGER; ch: CHAR; valid: BOOLEAN;
  BEGIN
    Add($2200$); i := 0; valid := TRUE;
    WHILE (i < LEN(text)) & (text[i] # 0X) & valid DO
      ch := text[i];
      valid := (i < maximum) & (ch >= 20X) & (ch < 7FX);
      IF valid THEN
        IF (ch = 22X) OR (ch = 5CX) OR (ch = ",") THEN
          command[commandLength] := 5CX; INC(commandLength)
        END;
        command[commandLength] := ch; INC(commandLength); INC(i)
      END
    END;
    Add($2200$)
    RETURN valid
  END Quote;

  PROCEDURE Start(text: ARRAY OF CHAR);
  BEGIN commandLength := 0; Add(text)
  END Start;

  PROCEDURE Live(): BOOLEAN;
  BEGIN RETURN (fault = OK) & (Timers.Time() - deadline < 0)
  END Live;

  PROCEDURE Put(b: BYTE);
    VAR sent: BOOLEAN;
  BEGIN
    sent := FALSE;
    WHILE ~sent & Live() DO
      sent := TCPUART.Write(b);
      IF ~sent THEN O.Pause END
    END
  END Put;

  PROCEDURE Answer(): INTEGER;
  BEGIN
    WHILE (reply = Pending) & Live() DO O.Pause END;
    IF (reply = Pending) & (fault = OK) THEN Fail(Timeout) END;
    IF fault # OK THEN reply := fault END
    RETURN reply
  END Answer;

  PROCEDURE Exchange(expected: INTEGER): INTEGER;
    VAR i: INTEGER;
  BEGIN
    expect := expected; reply := Pending;
    FOR i := 0 TO commandLength - 1 DO Put(ORD(command[i])) END;
    Put(0DH); Put(0AH)
    RETURN Answer()
  END Exchange;

  PROCEDURE Begin(timeout: INTEGER): INTEGER;
    VAR result: INTEGER;
  BEGIN
    result := OK;
    IF (timeout <= 0) OR (O.CurTask = NIL) THEN result := Invalid
    ELSIF busy THEN result := Busy
    ELSIF fault # OK THEN result := fault
    ELSIF ~ready THEN result := NotReady
    ELSE busy := TRUE; deadline := Timers.Time() + timeout
    END
    RETURN result
  END Begin;

  PROCEDURE Init*(timeout: INTEGER): INTEGER;
    VAR result: INTEGER;
  BEGIN
    result := Invalid;
    IF (timeout > 0) & (O.CurTask # NIL) THEN
      IF busy THEN result := Busy
      ELSIF fault # OK THEN result := fault
      ELSIF ready THEN result := OK
      ELSIF ~TCPUART.Claim(TCPUART.UDP) THEN result := Busy
      ELSE
        IF worker = NIL THEN worker := O.NewTask(descriptor, Service, 1, 0); O.InstallHi(worker, stack) END;
        busy := TRUE; deadline := Timers.Time() + timeout;
        Start("AT"); result := Exchange(WaitOK);
        IF result = OK THEN Start("ATE0"); result := Exchange(WaitOK) END;
        IF result = OK THEN Start("AT+CWMODE=1"); result := Exchange(WaitOK) END;
        IF result = OK THEN Start("AT+CIPMODE=0"); result := Exchange(WaitOK) END;
        IF result = OK THEN Start("AT+CIPMUX=1"); result := Exchange(WaitOK) END;
        IF result = OK THEN Start("AT+CIPDINFO=1"); result := Exchange(WaitOK) END;
        IF result = OK THEN Start("AT+CIPRECVMODE=0"); result := Exchange(WaitOK) END;
        ready := result = OK; busy := FALSE
      END
    END
    RETURN result
  END Init;

  PROCEDURE Join*(ssid, password: ARRAY OF CHAR; timeout: INTEGER): INTEGER;
    VAR result: INTEGER;
  BEGIN
    result := Begin(timeout);
    IF result = OK THEN
      IF bound THEN result := Busy
      ELSE
        Start("AT+CWJAP=");
        IF Quote(ssid, 32) THEN
          Add(",");
          IF Quote(password, 64) THEN result := Exchange(WaitOK)
          ELSE result := Invalid END
        ELSE result := Invalid
        END
      END;
      busy := FALSE
    END
    RETURN result
  END Join;

  PROCEDURE Bind*(port, timeout: INTEGER): INTEGER;
    VAR result: INTEGER;
  BEGIN
    result := Invalid;
    IF (port > 0) & (port <= 65535) THEN
      result := Begin(timeout);
      IF result = OK THEN
        IF bound THEN result := Busy
        ELSE
          ClearQueue; binding := TRUE;
          Start("AT+CIPSTART=0,");
          Add($22554450222C223132372E302E302E31222C312C00$); (*"UDP","127.0.0.1",1,*)
          AddNumber(port); Add(",2");
          result := Exchange(WaitOK); binding := FALSE;
          bound := result = OK;
          IF ~bound THEN ClearQueue END
        END;
        busy := FALSE
      END
    END
    RETURN result
  END Bind;

  PROCEDURE Close*(timeout: INTEGER): INTEGER;
    VAR result: INTEGER;
  BEGIN
    result := Begin(timeout);
    IF result = OK THEN
      IF bound THEN
        Start("AT+CIPCLOSE=0"); result := Exchange(WaitOK);
        IF result = OK THEN bound := FALSE; ClearQueue END
      ELSE result := Closed
      END;
      busy := FALSE
    END
    RETURN result
  END Close;

  PROCEDURE SendTo*(host: ARRAY OF CHAR; port: INTEGER; data: ARRAY OF BYTE;
                    length, timeout: INTEGER): INTEGER;
    VAR at, result, i: INTEGER;
  BEGIN
    at := 0; result := Invalid;
    IF (port > 0) & (port <= 65535) & (length > 0) & (length <= LEN(data)) &
       (length <= MaxDatagram) & IPv4(host, at, LEN(host)) &
       ((at = LEN(host)) OR (host[at] = 0X)) THEN
      result := Begin(timeout);
      IF result = OK THEN
        IF bound THEN
          Start("AT+CIPSEND=0,"); AddNumber(length); Add($2C2200$);
          Add(host); Add($222C00$); AddNumber(port);
          result := Exchange(WaitPrompt);
          IF result = OK THEN
            expect := WaitSend; reply := Pending;
            FOR i := 0 TO length - 1 DO Put(data[i]) END;
            result := Answer()
          END
        ELSE result := Closed
        END;
        busy := FALSE
      END
    END
    RETURN result
  END SendTo;

  PROCEDURE ReceiveFrom*(VAR data: ARRAY OF BYTE; VAR host: Host;
                         VAR port, length: INTEGER): INTEGER;
    VAR result, i: INTEGER;
  BEGIN
    port := 0; length := 0; host[0] := 0X;
    IF fault # OK THEN result := fault
    ELSIF ~bound THEN result := Closed
    ELSIF queued = 0 THEN result := WouldBlock
    ELSE
      host := queue[head].host; port := queue[head].port;
      length := queue[head].length; result := OK;
      IF length > LEN(data) THEN length := LEN(data); result := Truncated END;
      FOR i := 0 TO length - 1 DO data[i] := queue[head].data[i] END;
      head := (head + 1) MOD QueueSize; DEC(queued)
    END
    RETURN result
  END ReceiveFrom;

  PROCEDURE Recover*(timeout: INTEGER): INTEGER;
    (*Externally reset the ESP and wait for ready before calling this.*)
    VAR result: INTEGER;
  BEGIN
    result := Busy;
    IF (timeout <= 0) OR (O.CurTask = NIL) THEN result := Invalid
    ELSIF ~busy & (fault # OK) THEN
      fault := OK; used := 0; remaining := 0; reply := OK;
      result := Init(timeout)
    END
    RETURN result
  END Recover;

BEGIN
  ClearQueue; dropped := 0; remaining := 0; used := 0;
  reply := OK; expect := 0; fault := OK;
  ready := FALSE; busy := FALSE; bound := FALSE; binding := FALSE; worker := NIL
END UDPNet.
