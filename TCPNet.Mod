MODULE TCPNet;
  (*Static storage; task-facing calls sleep until the UART service completes.
    See TCPNet.md for protocol, memory and hardware requirements.*)
  IMPORT SYSTEM, O := COberon, Timers, TCPUART;
  CONST
    OK* = 0; Invalid* = 1; NotReady* = 2; NoSlot* = 3; Busy* = 4;
    Timeout* = 5; ATError* = 6; Closed* = 7; Overflow* = 8;
    Protocol* = 9; Disconnected* = 10;
    MaxLinks* = 5; BufferSize* = 512; MaxRequests* = 8; SendSize* = 1460;
    init = 0; join = 1; open = 2; close = 3; send = 4;
    command = 0; response = 1; payload = 2; sent = 3;
  TYPE
    Connection* = INTEGER; (*opaque generation-stamped handle; 0 is invalid*)
    Link = POINTER TO LinkDesc;
    LinkDesc = RECORD
      id, handle, head, count, error: INTEGER;
      reserved, connected, writing: BOOLEAN;
      reader: O.Task;
      buffer: ARRAY BufferSize OF BYTE
    END;
    Request = POINTER TO RequestDesc;
    RequestDesc = RECORD
      used: BOOLEAN;
      next: Request;
      task: O.Task;
      c: Link;
      op, deadline, result, adr, length, count, step: INTEGER;
      text: ARRAY 256 OF CHAR
    END;
  VAR
    links: ARRAY MaxLinks OF Link;
    linkStore: ARRAY MaxLinks OF LinkDesc;
    requests: ARRAY MaxRequests OF RequestDesc;
    first, last, current: Request;
    worker: O.Task;
    ready, started: BOOLEAN;
    fault, phase, tx, textLen, lineLen, remaining, rxID, i, generation: INTEGER;
    line: ARRAY 256 OF CHAR;

  PROCEDURE Notify(c: Link);
  BEGIN
    IF (c # NIL) & (c.reader # NIL) THEN
      IF (c.reader.state = O.sleep) OR (c.reader.state = O.waiting) THEN
        O.Wake(c.reader)
      END
    END
  END Notify;

  PROCEDURE Finish(result: INTEGER);
    VAR r: Request;
  BEGIN r := current; current := NIL;
    r.result := result;
    O.Wake(r.task)
  END Finish;

  PROCEDURE Fail(result: INTEGER);
    VAR i: INTEGER;
  BEGIN fault := result; ready := FALSE;
    FOR i := 0 TO MaxLinks - 1 DO
      IF links[i] # NIL THEN
        links[i].connected := FALSE; links[i].error := result; Notify(links[i])
      END
    END;
    IF current # NIL THEN Finish(result) END;
    WHILE first # NIL DO
      current := first; first := first.next; Finish(result)
    END;
    last := NIL
  END Fail;

  PROCEDURE Add(VAR text: ARRAY OF CHAR; s: ARRAY OF CHAR);
    VAR i, n: INTEGER;
  BEGIN n := 0; WHILE text[n] # 0X DO INC(n) END;
    i := 0;
    WHILE s[i] # 0X DO ASSERT(n < LEN(text) - 1);
      text[n] := s[i]; INC(n); INC(i)
    END;
    text[n] := 0X
  END Add;

  PROCEDURE Number(VAR text: ARRAY OF CHAR; n: INTEGER);
    VAR a: ARRAY 12 OF CHAR;
      i, j: INTEGER;
  BEGIN i := 0;
    REPEAT a[i] := CHR(n MOD 10 + 30H); n := n DIV 10; INC(i) UNTIL n = 0;
    j := 0; WHILE text[j] # 0X DO INC(j) END;
    WHILE i > 0 DO DEC(i); text[j] := a[i]; INC(j) END;
    text[j] := 0X
  END Number;

  PROCEDURE Quote(VAR text: ARRAY OF CHAR; s: ARRAY OF CHAR): BOOLEAN;
    VAR i, n: INTEGER;
      valid: BOOLEAN;
  BEGIN n := 0; WHILE text[n] # 0X DO INC(n) END;
    valid := n < LEN(text) - 18;
    IF valid THEN text[n] := 22X; INC(n) END;
    i := 0;
    WHILE valid & (i < LEN(s)) & (s[i] # 0X) DO
      IF (s[i] < 20X) OR (s[i] = 7FX) THEN valid := FALSE
      ELSE
        IF (s[i] = 22X) OR (s[i] = 5CX) OR (s[i] = 2CX) THEN
          IF n < LEN(text) - 19 THEN text[n] := 5CX; INC(n)
          ELSE valid := FALSE END
        END;
        IF valid & (n < LEN(text) - 18) THEN text[n] := s[i]; INC(n)
        ELSE valid := FALSE END
      END;
      INC(i)
    END;
    valid := valid & (i < LEN(s));
    IF valid THEN text[n] := 22X; INC(n); text[n] := 0X END
    RETURN valid
  END Quote;

  PROCEDURE Prepare;
  BEGIN
    IF current.op = init THEN
      CASE current.step OF
        0: current.text := "AT" |
        1: current.text := "ATE0" |
        2: current.text := "AT+CWMODE=1" |
        3: current.text := "AT+CIPMODE=0" |
        4: current.text := "AT+CIPMUX=1" |
        5: current.text := "AT+CIPDINFO=0" |
        6: current.text := "AT+CIPRECVMODE=0"
      END
    END;
    textLen := 0;
    WHILE current.text[textLen] # 0X DO INC(textLen) END;
    current.text[textLen] := 0DX; current.text[textLen + 1] := 0AX;
    INC(textLen, 2); tx := 0; phase := command
  END Prepare;

  PROCEDURE Line;
    VAR id, i: INTEGER;
      c: Link;
  BEGIN line[lineLen] := 0X;
    IF line = "ready" THEN Fail(Disconnected)
    ELSIF line = "WIFI DISCONNECT" THEN
      IF (current = NIL) OR ((current.op # join) & (current.op # init)) THEN
        Fail(Disconnected)
      END
    ELSE
      IF (lineLen >= 2) & (line[0] >= 30X) & (line[0] <= 34X) & (line[1] = 2CX) THEN
        id := ORD(line[0]) - 30H; c := links[id];
        IF (c # NIL) & c.reserved THEN
          i := 2;
          WHILE i <= lineLen DO line[i - 2] := line[i]; INC(i) END;
          IF line = "CONNECT" THEN c.connected := TRUE
          ELSIF line = "CLOSED" THEN c.connected := FALSE; Notify(c)
          END
        END
      ELSIF (current # NIL) & (phase # command) THEN
        IF (line = "ERROR") OR (line = "FAIL") OR (line = "SEND FAIL") THEN
          IF current.op = init THEN Fail(ATError)
          ELSIF (current.op = open) & current.c.connected THEN Fail(Protocol)
          ELSE Finish(ATError) END
        ELSIF line = "OK" THEN
          IF current.op = init THEN
            IF current.step = 6 THEN ready := TRUE; Finish(OK)
            ELSE INC(current.step); Prepare END
          ELSIF current.op = open THEN
            IF current.c.connected THEN Finish(OK) ELSE Finish(Closed) END
          ELSIF current.op = close THEN
            current.c.connected := FALSE; Notify(current.c); Finish(OK)
          ELSIF current.op = join THEN Finish(OK)
          END
        ELSIF (line = "SEND OK") & (current.op = send) & (phase = sent) THEN
          INC(current.count, current.length); Finish(OK)
        END
      END
    END;
    lineLen := 0
  END Line;

  PROCEDURE Header;
    VAR i, n: INTEGER;
      valid: BOOLEAN;
  BEGIN
    valid := (lineLen >= 8) & (line[5] >= 30X) & (line[5] <= 34X) & (line[6] = 2CX);
    i := 7; n := 0;
    WHILE valid & (i < lineLen) DO
      valid := (line[i] >= 30X) & (line[i] <= 39X) & (n <= 6553);
      IF valid THEN n := n * 10 + ORD(line[i]) - 30H END;
      INC(i)
    END;
    IF valid & (n <= 65535) THEN
      rxID := ORD(line[5]) - 30H; remaining := n; lineLen := 0
    ELSE Fail(Protocol)
    END
  END Header;

  PROCEDURE ByteIn(b: BYTE);
    VAR c: Link;
  BEGIN
    IF remaining > 0 THEN
      c := links[rxID];
      IF (c # NIL) & c.reserved & (c.error = OK) THEN
        IF c.count < BufferSize THEN
          c.buffer[(c.head + c.count) MOD BufferSize] := b; INC(c.count)
        ELSE c.error := Overflow; c.count := 0
        END;
        Notify(c)
      END;
      DEC(remaining)
    ELSIF (b = 3EH) & (lineLen = 0) & (current # NIL) &
        (current.op = send) & (phase = response) THEN
      phase := payload; tx := 0
    ELSIF (b = 20H) & (lineLen = 0) THEN (*space following prompt*)
    ELSIF b = 0AH THEN Line
    ELSIF b # 0DH THEN
      IF (b = 3AH) & (lineLen >= 5) & (line[0] = 2BX) &
          (line[1] = 49X) & (line[2] = 50X) & (line[3] = 44X) & (line[4] = 2CX) THEN Header
      ELSIF lineLen < LEN(line) - 1 THEN line[lineLen] := CHR(b); INC(lineLen)
      ELSE Fail(Protocol)
      END
    END
  END ByteIn;

  PROCEDURE Service;
    VAR b: BYTE;
      budget: INTEGER;
      available: BOOLEAN;
  BEGIN
    IF fault = OK THEN
      budget := 256; available := TRUE;
      WHILE (budget > 0) & available & (fault = OK) DO
        available := TCPUART.Read(b);
        IF available THEN ByteIn(b); DEC(budget) END
      END;
      IF (current # NIL) & (Timers.Time() - current.deadline >= 0) THEN Fail(Timeout) END;
      IF (current = NIL) & (first # NIL) & (fault = OK) THEN
        current := first; first := first.next;
        IF first = NIL THEN last := NIL END;
        IF Timers.Time() - current.deadline >= 0 THEN Finish(Timeout)
        ELSIF (current.op = send) & ~current.c.connected THEN Finish(Closed)
        ELSE Prepare END
      END;
      budget := 64; available := TRUE;
      WHILE (current # NIL) & (budget > 0) & available &
          ((phase = command) OR (phase = payload)) DO
        IF phase = command THEN b := ORD(current.text[tx])
        ELSE SYSTEM.GET(current.adr + tx, b) END;
        available := TCPUART.Write(b);
        IF available THEN
          INC(tx); DEC(budget);
          IF (phase = command) & (tx = textLen) THEN phase := response
          ELSIF (phase = payload) & (tx = current.length) THEN phase := sent
          END
        END
      END
    END
  END Service;

  PROCEDURE New(op, timeout: INTEGER): Request;
    VAR r: Request;
      i: INTEGER;
  BEGIN i := 0; r := NIL;
    WHILE (i < MaxRequests) & requests[i].used DO INC(i) END;
    IF i < MaxRequests THEN
      r := SYSTEM.VAL(Request, SYSTEM.ADR(requests[i])); r.used := TRUE;
      r.op := op; r.task := O.CurTask;
      r.deadline := Timers.Time() + timeout; r.result := NotReady;
      r.c := NIL; r.next := NIL; r.step := 0; r.count := 0
    END
    RETURN r
  END New;

  PROCEDURE Submit(r: Request): INTEGER;
    VAR result: INTEGER;
  BEGIN
    IF last = NIL THEN first := r ELSE last.next := r END;
    last := r; O.Suspend(0); result := r.result
    RETURN result
  END Submit;

  PROCEDURE Recycle(r: Request);
  BEGIN r.used := FALSE END Recycle;

  PROCEDURE Valid(c: Connection): BOOLEAN;
    VAR p: Link;
      valid: BOOLEAN;
  BEGIN valid := FALSE;
    IF c > 0 THEN
      p := links[c MOD MaxLinks];
      valid := (p # NIL) & p.reserved & (p.handle = c)
    END
    RETURN valid
  END Valid;

  PROCEDURE Init*(timeout: INTEGER): INTEGER;
    VAR r: Request;
      result: INTEGER;
  BEGIN result := Busy;
    IF timeout <= 0 THEN result := Invalid
    ELSIF ~started THEN
      r := New(init, timeout);
      IF r # NIL THEN
        started := TRUE;
        IF worker = NIL THEN worker := O.NewTask(Service, 1, 0); O.InstallHi(worker) END;
        result := Submit(r); Recycle(r)
      END
    ELSIF fault # OK THEN result := fault
    ELSIF ready THEN result := OK
    END
    RETURN result
  END Init;

  PROCEDURE Join*(ssid, password: ARRAY OF CHAR; timeout: INTEGER): INTEGER;
    VAR r: Request;
      result, i: INTEGER;
      free: BOOLEAN;
  BEGIN result := NotReady; free := TRUE;
    FOR i := 0 TO MaxLinks - 1 DO IF (links[i] # NIL) & links[i].reserved THEN free := FALSE END END;
    IF timeout <= 0 THEN result := Invalid
    ELSIF ~free THEN result := Busy
    ELSIF ready THEN
      r := New(join, timeout);
      IF r = NIL THEN result := Busy
      ELSE
        r.text := "AT+CWJAP=";
        IF Quote(r.text, ssid) THEN
          Add(r.text, ",");
          IF Quote(r.text, password) THEN result := Submit(r) ELSE result := Invalid END
        ELSE result := Invalid END;
        Recycle(r)
      END
    END
    RETURN result
  END Join;

  PROCEDURE Open*(host: ARRAY OF CHAR; port, timeout: INTEGER; VAR c: Connection): INTEGER;
    VAR r: Request;
      p: Link;
      id, result: INTEGER;
  BEGIN c := 0; result := NotReady;
    IF (port <= 0) OR (port > 65535) OR (timeout <= 0) THEN result := Invalid
    ELSIF ready THEN
      id := 0;
      WHILE (id < MaxLinks) & (links[id] # NIL) & links[id].reserved DO INC(id) END;
      IF (id = MaxLinks) OR (generation > 7FFFFFF0H) THEN result := NoSlot
      ELSE
        r := New(open, timeout);
        IF r = NIL THEN result := Busy
        ELSE
          r.text := "AT+CIPSTART="; Number(r.text, id);
          Add(r.text, ",");
          IF Quote(r.text, "TCP") THEN Add(r.text, ",") END;
          IF Quote(r.text, host) THEN
            Add(r.text, ","); Number(r.text, port);
            p := links[id];
            INC(generation, MaxLinks); p.handle := generation + id;
            p.id := id; p.reserved := TRUE; p.connected := FALSE; p.writing := FALSE;
            p.reader := NIL; p.head := 0; p.count := 0; p.error := OK;
            r.c := p; result := Submit(r);
            IF result = OK THEN c := p.handle
            ELSIF fault = OK THEN p.reserved := FALSE END
          ELSE result := Invalid END;
          Recycle(r)
        END
      END
    END
    RETURN result
  END Open;

  PROCEDURE Close*(c: Connection; timeout: INTEGER): INTEGER;
    VAR r: Request;
      p: Link;
      result: INTEGER;
  BEGIN result := Invalid;
    IF Valid(c) & (timeout > 0) THEN
      p := links[c MOD MaxLinks];
      IF p.writing OR (p.reader # NIL) THEN result := Busy
      ELSIF fault # OK THEN result := fault
      ELSIF ~p.connected THEN p.reserved := FALSE; result := OK
      ELSE
        r := New(close, timeout);
        IF r = NIL THEN result := Busy
        ELSE
          p.writing := TRUE; r.c := p;
          r.text := "AT+CIPCLOSE="; Number(r.text, p.id);
          result := Submit(r); Recycle(r); p.writing := FALSE;
          IF result = OK THEN p.reserved := FALSE END
        END
      END
    END
    RETURN result
  END Close;

  PROCEDURE Send*(c: Connection; VAR data: ARRAY OF BYTE; length, timeout: INTEGER;
      VAR count: INTEGER): INTEGER;
    VAR r: Request;
      p: Link;
      result, deadline, chunk: INTEGER;
  BEGIN count := 0; result := Invalid;
    IF Valid(c) & (length >= 0) & (length <= LEN(data)) & (timeout > 0) THEN
      p := links[c MOD MaxLinks];
      result := OK;
      IF p.writing THEN result := Busy
      ELSIF fault # OK THEN result := fault
      ELSIF ~p.connected THEN result := Closed
      ELSE
        p.writing := TRUE; deadline := Timers.Time() + timeout;
        WHILE (count < length) & (result = OK) DO
          chunk := length - count; IF chunk > SendSize THEN chunk := SendSize END;
          r := New(send, timeout);
          IF r = NIL THEN result := Busy
          ELSE
            r.deadline := deadline; r.c := p;
            r.adr := SYSTEM.ADR(data) + count; r.length := chunk;
            r.text := "AT+CIPSEND="; Number(r.text, p.id); Add(r.text, ","); Number(r.text, chunk);
            result := Submit(r); INC(count, r.count); Recycle(r)
          END
        END;
        p.writing := FALSE
      END
    END
    RETURN result
  END Send;

  PROCEDURE Receive*(c: Connection; VAR data: ARRAY OF BYTE; maximum, timeout: INTEGER;
      VAR count: INTEGER): INTEGER;
    VAR deadline, result: INTEGER;
      p: Link;
  BEGIN count := 0; result := Invalid;
    IF Valid(c) & (maximum > 0) & (maximum <= LEN(data)) & (timeout >= 0) THEN
      p := links[c MOD MaxLinks];
      IF p.reader # NIL THEN result := Busy
      ELSE
        p.reader := O.CurTask; deadline := Timers.Time() + timeout;
        WHILE (p.count = 0) & p.connected & (p.error = OK) &
            ((timeout = 0) OR (Timers.Time() - deadline < 0)) DO
          IF timeout = 0 THEN O.Suspend(0) ELSE O.After(deadline) END
        END;
        p.reader := NIL;
        IF p.error # OK THEN result := p.error
        ELSIF p.count > 0 THEN
          WHILE (count < maximum) & (p.count > 0) DO
            data[count] := p.buffer[p.head]; p.head := (p.head + 1) MOD BufferSize;
            DEC(p.count); INC(count)
          END;
          result := OK
        ELSIF ~p.connected THEN result := Closed
        ELSE result := Timeout END
      END
    END
    RETURN result
  END Receive;

  PROCEDURE Recover*(timeout: INTEGER): INTEGER;
    (*Caller MUST have externally reset/power-cycled the ESP and waited for boot.
      There is no safe in-band escape after a partial CIPSEND payload.*)
    VAR result, i: INTEGER;
      idle: BOOLEAN;
  BEGIN result := Busy; idle := TRUE;
    FOR i := 0 TO MaxRequests - 1 DO IF requests[i].used THEN idle := FALSE END END;
    FOR i := 0 TO MaxLinks - 1 DO
      IF (links[i].reader # NIL) OR links[i].writing THEN idle := FALSE END
    END;
    IF timeout <= 0 THEN result := Invalid
    ELSIF (fault # OK) & idle THEN
      FOR i := 0 TO MaxLinks - 1 DO
        IF links[i] # NIL THEN links[i].reserved := FALSE END
      END;
      lineLen := 0; remaining := 0; fault := OK; started := FALSE;
      result := Init(timeout)
    END
    RETURN result
  END Recover;

  PROCEDURE Status*(): INTEGER;
    VAR result: INTEGER;
  BEGIN result := fault;
    IF (result = OK) & ~ready THEN result := NotReady END
    RETURN result
  END Status;

BEGIN
  FOR i := 0 TO MaxLinks - 1 DO
    links[i] := SYSTEM.VAL(Link, SYSTEM.ADR(linkStore[i]));
    links[i].reserved := FALSE; links[i].reader := NIL; links[i].writing := FALSE
  END;
  FOR i := 0 TO MaxRequests - 1 DO requests[i].used := FALSE END; first := NIL; last := NIL; current := NIL; ready := FALSE; started := FALSE;
  fault := OK; generation := 0; worker := NIL; lineLen := 0; remaining := 0
END TCPNet.
