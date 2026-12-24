MODULE TCPNet;
  (*Static storage; task-facing calls sleep until the UART service completes.
    See TCPNet.md for protocol, memory and hardware requirements.*)
  IMPORT SYSTEM, O := COberon, Timers, TCPUART;
  CONST
    OK* = 0; Invalid* = 1; NotReady* = 2; NoSlot* = 3; Busy* = 4;
    Timeout* = 5; ATError* = 6; Closed* = 7; Overflow* = 8;
    Protocol* = 9; Disconnected* = 10;
    MaxLinks* = 5; BufferSize* = 512; MaxRequests* = 8; SendSize* = 1460;
    init = 0; join = 1; open = 2; close = 3; send = 4; listen = 5; unlisten = 6;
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
      next: Request;
      task: O.Task;  (*NIL marks a free slot; only the caller releases it.*)
      c: Link;
      deadline, result, adr, length: INTEGER;
      handle: Connection; (*owner of a queued send or close*)
      op, step: BYTE;
      text, textSize: INTEGER  (*caller-owned command for Join/Open*)
    END;
  VAR
    (*Every link pointer is permanently bound to its static linkStore slot.*)
    links: ARRAY MaxLinks OF Link;
    linkStore: ARRAY MaxLinks OF LinkDesc;
    requests: ARRAY MaxRequests OF RequestDesc;
    first, last, current: Request;
    worker, acceptor: O.Task;
    workerStack: ARRAY 256 * O.StackScale OF BYTE;
    workerDesc: O.TaskDesc;
    ready, started, listening, configuring: BOOLEAN;
    fault, phase, tx, textLen, lineLen, remaining, rxID, i, generation: INTEGER;
    line: ARRAY 256 OF CHAR;
    commandText: ARRAY 32 OF CHAR;
    txAddress: INTEGER;
    receiveOwner, openOwner: Link;
    openAddress, openSize: INTEGER;
    receiveAddress, receiveSize, listenerAddress, listenerSize: INTEGER;

  PROCEDURE Notify(task: O.Task);
  BEGIN
    IF (task # NIL) & ((task.state = O.sleep) OR (task.state = O.waiting)) THEN
      O.Wake(task)
    END
  END Notify;

  PROCEDURE Finish(result: INTEGER);
    VAR r: Request;
  BEGIN r := current; current := NIL; txAddress := 0;
    r.text := 0; r.result := result;
    O.Wake(r.task)
  END Finish;

  PROCEDURE Fail(result: INTEGER);
    VAR i: INTEGER; p: Link;
  BEGIN fault := result; ready := FALSE; listening := FALSE; Notify(acceptor);
    FOR i := 0 TO MaxLinks - 1 DO
      p := links[i]; p.connected := FALSE; p.error := result; Notify(p.reader)
    END;
    IF current # NIL THEN Finish(result) END;
    WHILE first # NIL DO
      current := first; first := first.next; Finish(result)
    END;
    last := NIL
  END Fail;

  PROCEDURE Length(text: ARRAY OF CHAR): INTEGER;
    VAR n: INTEGER;
  BEGIN n := 0; WHILE text[n] # 0X DO INC(n) END
    RETURN n
  END Length;

  PROCEDURE Add(VAR text: ARRAY OF CHAR; s: ARRAY OF CHAR);
    VAR i, n: INTEGER;
  BEGIN n := Length(text);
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
    j := Length(text);
    WHILE i > 0 DO DEC(i); text[j] := a[i]; INC(j) END;
    text[j] := 0X
  END Number;

  PROCEDURE Quote(VAR text: ARRAY OF CHAR; s: ARRAY OF CHAR): BOOLEAN;
    VAR i, n: INTEGER;
      valid: BOOLEAN;
  BEGIN n := Length(text);
    valid := n < LEN(text) - 18;
    IF valid THEN text[n] := 22X; INC(n) END;
    i := 0;
    WHILE valid & (s[i] # 0X) DO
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
    IF valid THEN text[n] := 22X; INC(n); text[n] := 0X END
    RETURN valid
  END Quote;

  PROCEDURE Reserve(c: Link);
  BEGIN
    IF c = receiveOwner THEN receiveOwner := NIL END;
    IF c = openOwner THEN openOwner := NIL END;
    c.handle := 0; c.reserved := TRUE; c.connected := FALSE; c.writing := FALSE;
    c.reader := NIL; c.head := 0; c.count := 0; c.error := OK
  END Reserve;

  PROCEDURE Handle(c: Link): Connection;
  BEGIN INC(generation, MaxLinks)
    RETURN generation + c.id
  END Handle;

  PROCEDURE HasLinks(): BOOLEAN;
    VAR id: INTEGER;
  BEGIN id := 0;
    WHILE (id < MaxLinks) & ~links[id].reserved DO INC(id) END
    RETURN id < MaxLinks
  END HasLinks;

  PROCEDURE ListenerPeer(): Connection;
    VAR handle: Connection;
  BEGIN
    handle := 0;
    IF listening & (receiveOwner # NIL) & receiveOwner.connected THEN handle := receiveOwner.handle END
    RETURN handle
  END ListenerPeer;

  PROCEDURE Inbound(c: Link);
  BEGIN
    c.handle := 0; c.connected := TRUE;
    IF (listenerSize > 0) & (receiveOwner = NIL) & (c.count = 0) THEN
      receiveAddress := listenerAddress; receiveSize := listenerSize; receiveOwner := c
    END;
    Notify(acceptor)
  END Inbound;

  PROCEDURE CopyRing(c: Link; address: INTEGER);
    VAR i: INTEGER;
  BEGIN
    FOR i := 0 TO c.count-1 DO
      SYSTEM.PUT(address+i, c.buffer[(c.head+i) MOD BufferSize])
    END;
    c.head := 0
  END CopyRing;

  PROCEDURE EndCommand(VAR text: ARRAY OF CHAR): INTEGER;
    VAR n: INTEGER;
  BEGIN
    n := Length(text); text[n] := 0DX; text[n + 1] := 0AX
    RETURN n + 2
  END EndCommand;

  PROCEDURE SetCommand(VAR text: ARRAY OF CHAR; r: Request);
    (*The submitting task keeps these bytes live until Finish wakes it.*)
  BEGIN
    r.text := SYSTEM.ADR(text); r.textSize := EndCommand(text)
  END SetCommand;

  PROCEDURE Prepare;
    VAR r: Request;
  BEGIN r := current;
    IF (r.op = join) OR (r.op = open) THEN
      txAddress := r.text; textLen := r.textSize
    ELSE
      CASE r.op OF
        init:
          CASE r.step OF
            0: commandText := "AT" |
            1: commandText := "ATE0" |
            2: commandText := "AT+CWMODE=1" |
            3: commandText := "AT+CIPMODE=0" |
            4: commandText := "AT+CIPMUX=1" |
            5: commandText := "AT+CIPDINFO=0" |
            6: commandText := "AT+CIPRECVMODE=0"
          END |
        close:
          commandText := "AT+CIPCLOSE="; Number(commandText, r.c.id) |
        send:
          commandText := "AT+CIPSEND="; Number(commandText, r.c.id);
          Add(commandText, ","); Number(commandText, r.length) |
        listen:
          IF r.step = 0 THEN commandText := "AT+CIPSERVERMAXCONN=1"
          ELSE commandText := "AT+CIPSERVER=1,"; Number(commandText, r.length)
          END |
        unlisten:
          commandText := "AT+CIPSERVER=0,1"
      END;
      txAddress := SYSTEM.ADR(commandText); textLen := EndCommand(commandText)
    END;
    tx := 0; phase := command
  END Prepare;

  PROCEDURE Line;
    VAR id, i: INTEGER;
      c: Link; r: Request;
  BEGIN r := current; line[lineLen] := 0X;
    IF line = "ready" THEN Fail(Disconnected)
    ELSIF line = "WIFI DISCONNECT" THEN
      IF (r = NIL) OR ((r.op # join) & (r.op # init)) THEN
        Fail(Disconnected)
      END
    ELSE
      IF (lineLen >= 2) & (line[0] >= 30X) & (line[0] <= 34X) & (line[1] = 2CX) THEN
        id := ORD(line[0]) - 30H; c := links[id];
        i := 2;
        WHILE i <= lineLen DO line[i - 2] := line[i]; INC(i) END;
        IF line = "CONNECT" THEN
          IF (r # NIL) & (r.op = open) & (r.c = c) THEN
            c.connected := TRUE
          ELSIF listening OR ((r # NIL) & (r.op = listen) & (r.step = 1) & (phase = response)) THEN
            IF ~c.reserved OR ~c.connected THEN
              (*A completed request can wake a caller without it running yet.
                The modem may already have assigned this ID to another peer.*)
              IF c.writing & (r # NIL) & (r.c = c) &
                 ((r.op = send) OR (r.op = close)) THEN Fail(Protocol)
              ELSE
                Notify(c.reader); Reserve(c); Inbound(c)
              END
            END
          END
        ELSIF (line = "CLOSED") & c.reserved THEN
          c.connected := FALSE; Notify(c.reader);
          IF (r # NIL) & (r.op = open) THEN
            IF (r.adr < 0) & (r.c = c) THEN c.head := 0; c.count := 0; c.error := OK
            ELSIF (r.adr > 0) & (r.adr = c.handle) THEN Fail(Protocol)
            END
          END;
          IF c.handle = 0 THEN
            c.reserved := FALSE;
            IF c = receiveOwner THEN receiveOwner := NIL END
          END
        END
      ELSIF (r # NIL) & (phase # command) THEN
        IF (line = "ERROR") OR (line = "FAIL") OR (line = "SEND FAIL") THEN
          IF r.op = init THEN Fail(ATError)
          ELSIF (r.op = open) & r.c.connected THEN
            IF r.adr < 0 THEN Inbound(r.c); Finish(Busy)
            ELSE Fail(Protocol)
            END
          ELSIF (r.op = listen) & HasLinks() THEN Fail(Protocol)
          ELSE Finish(ATError) END
        ELSIF line = "OK" THEN
          IF r.op = init THEN
            IF r.step = 6 THEN ready := TRUE; Finish(OK)
            ELSE INC(r.step); Prepare END
          ELSIF r.op = open THEN
            IF r.c.connected THEN
              IF (openOwner = NIL) & (openSize > 0) & (r.c.error = OK) THEN
                CopyRing(r.c, openAddress); openOwner := r.c
              END;
              Finish(OK)
            ELSE Finish(Closed)
            END
          ELSIF r.op = close THEN
            r.c.connected := FALSE; Notify(r.c.reader); Finish(OK)
          ELSIF r.op = listen THEN
            IF r.step = 0 THEN INC(r.step); Prepare
            ELSE listening := TRUE; Finish(OK) END
          ELSIF r.op = unlisten THEN
            listening := FALSE;
            FOR i := 0 TO MaxLinks - 1 DO
              links[i].reserved := FALSE; links[i].connected := FALSE
            END;
            openOwner := NIL; Finish(OK)
          ELSIF r.op = join THEN Finish(OK)
          END
        ELSIF (line = "SEND OK") & (r.op = send) & (phase = sent) THEN
          Finish(OK)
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

  PROCEDURE Ring(c: Link; VAR address, size: INTEGER);
  BEGIN
    IF c = receiveOwner THEN address := receiveAddress; size := receiveSize
    ELSIF c = openOwner THEN address := openAddress; size := openSize
    ELSE address := 0; size := BufferSize
    END
  END Ring;

  PROCEDURE ByteIn(b: BYTE);
    VAR c: Link; address, size, index: INTEGER;
  BEGIN
    IF remaining > 0 THEN
      c := links[rxID];
      IF c.reserved & (c.error = OK) THEN
        Ring(c, address, size);
        IF c.count < size THEN
          index := (c.head+c.count) MOD size;
          IF address # 0 THEN SYSTEM.PUT(address+index, b)
          ELSE c.buffer[index] := b END;
          INC(c.count)
        ELSE c.error := Overflow; c.count := 0
        END;
        Notify(c.reader)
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
    VAR b: BYTE; r: Request;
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
        ELSIF ((current.op = send) OR (current.op = close)) &
              (~current.c.connected OR (current.c.handle # current.handle)) THEN Finish(Closed)
        ELSIF (current.op = open) & ((current.c.handle # current.length) OR
              ((current.adr >= 0) & (ListenerPeer() # current.adr))) THEN Finish(Closed)
        ELSE Prepare END
      END;
      (*TCPUART.Write does not yield or parse replies; current stays stable. *)
      r := current; budget := 64; available := TRUE;
      WHILE (r # NIL) & (budget > 0) & available &
          ((phase = command) OR (phase = payload)) DO
        IF phase = command THEN SYSTEM.GET(txAddress + tx, b)
        ELSE SYSTEM.GET(r.adr + tx, b) END;
        available := TCPUART.Write(b);
        IF available THEN
          INC(tx); DEC(budget);
          IF (phase = command) & (tx = textLen) THEN phase := response
          ELSIF (phase = payload) & (tx = r.length) THEN phase := sent
          END
        END
      END
    END
  END Service;

  PROCEDURE New(op, timeout: INTEGER): Request;
    VAR r: Request;
      i: INTEGER;
  BEGIN i := 0; r := NIL;
    WHILE (i < MaxRequests) & (requests[i].task # NIL) DO INC(i) END;
    IF (i < MaxRequests) & (O.CurTask # NIL) THEN
      r := SYSTEM.VAL(Request, SYSTEM.ADR(requests[i]));
      r.op := op; r.task := O.CurTask;
      r.deadline := Timers.Time() + timeout; r.result := NotReady;
      r.c := NIL; r.next := NIL; r.step := 0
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

  PROCEDURE Find(c: Connection): Link;
    VAR p: Link;
  BEGIN p := NIL;
    IF c > 0 THEN
      p := links[c MOD MaxLinks];
      IF ~p.reserved OR (p.handle # c) THEN p := NIL END
    END
    RETURN p
  END Find;

  PROCEDURE Init*(timeout: INTEGER): INTEGER;
    VAR r: Request;
      result: INTEGER;
  BEGIN result := Busy;
    IF timeout <= 0 THEN result := Invalid
    ELSIF ~started THEN
      IF TCPUART.Claim(TCPUART.TCP) THEN
        r := New(init, timeout);
        IF r # NIL THEN
          started := TRUE;
          IF worker = NIL THEN worker := O.NewTask(workerDesc, Service, 1, 0); O.InstallHi(worker, workerStack) END;
          result := Submit(r); r.task := NIL
        END
      END
    ELSIF fault # OK THEN result := fault
    ELSIF ready THEN result := OK
    END
    RETURN result
  END Init;

  PROCEDURE Join*(ssid, password: ARRAY OF CHAR; timeout: INTEGER): INTEGER;
    VAR r: Request; text: ARRAY 256 OF CHAR;
      result: INTEGER;
  BEGIN result := NotReady;
    IF timeout <= 0 THEN result := Invalid
    ELSIF listening OR configuring OR HasLinks() THEN result := Busy
    ELSIF ready THEN
      r := New(join, timeout);
      IF r = NIL THEN result := Busy
      ELSE
        text := "AT+CWJAP=";
        IF Quote(text, ssid) THEN
          Add(text, ",");
          IF Quote(text, password) THEN SetCommand(text, r); result := Submit(r) ELSE result := Invalid END
        ELSE result := Invalid END;
        r.task := NIL
      END
    END
    RETURN result
  END Join;

  PROCEDURE ListenPort(port, timeout, address, size: INTEGER): INTEGER;
    (*One ESP listener and one incoming TCP peer at a time. Port zero stops it.*)
    VAR op, result: INTEGER; r: Request;
  BEGIN result := NotReady;
    IF (port < 0) OR (port > 65535) OR (timeout <= 0) THEN result := Invalid
    ELSIF fault # OK THEN result := fault
    ELSIF ready THEN
      IF configuring OR (acceptor # NIL) OR HasLinks() THEN result := Busy
      ELSIF (port = 0) & ~listening THEN result := OK
      ELSIF (port # 0) & listening THEN result := Busy
      ELSE
        IF port = 0 THEN op := unlisten ELSE op := listen END;
        r := New(op, timeout);
        IF r = NIL THEN result := Busy
        ELSE
          IF port # 0 THEN
            r.length := port;
            listenerAddress := address; listenerSize := size
          END;
          configuring := TRUE; result := Submit(r);
          r.task := NIL; configuring := FALSE;
          IF ((port = 0) & (result = OK)) OR ((port # 0) & (result # OK)) THEN
            listenerSize := 0
          END
        END
      END
    END
    RETURN result
  END ListenPort;

  PROCEDURE Listen*(port, timeout: INTEGER): INTEGER;
  BEGIN RETURN ListenPort(port, timeout, 0, 0)
  END Listen;

  PROCEDURE ListenBuffered*(port, timeout: INTEGER; VAR storage: ARRAY OF BYTE): INTEGER;
    (*Keep storage alive until the server stops or Recover succeeds.*)
    VAR result: INTEGER;
  BEGIN
    result := Invalid;
    IF (port > 0) & (LEN(storage) >= BufferSize) THEN
      result := ListenPort(port, timeout, SYSTEM.ADR(storage), LEN(storage))
    END
    RETURN result
  END ListenBuffered;

  PROCEDURE Accept*(timeout: INTEGER; VAR c: Connection): INTEGER;
    VAR i, deadline, result: INTEGER;
  BEGIN c := 0; result := NotReady;
    IF timeout < 0 THEN result := Invalid
    ELSIF fault # OK THEN result := fault
    ELSIF acceptor # NIL THEN result := Busy
    ELSIF listening & ~configuring THEN
      acceptor := O.CurTask; deadline := Timers.Time() + timeout;
      REPEAT
        i := 0;
        WHILE (i < MaxLinks) & (~links[i].reserved OR (links[i].handle # 0)) DO INC(i) END;
        IF fault # OK THEN result := fault
        ELSIF i < MaxLinks THEN
          IF generation > 7FFFFFF0H THEN result := NoSlot
          ELSE c := Handle(links[i]); links[i].handle := c; result := OK END
        ELSIF timeout = 0 THEN O.Suspend(0)
        ELSIF Timers.Time() - deadline < 0 THEN O.After(deadline)
        ELSE result := Timeout
        END
      UNTIL result # NotReady;
      acceptor := NIL
    END
    RETURN result
  END Accept;

  PROCEDURE SetOpenBuffer*(VAR storage: ARRAY OF BYTE): INTEGER;
    (*The first outgoing link borrows this ring separately from the listener.
      Keep storage live until replacing it with another ring or an empty array.*)
    VAR result: INTEGER;
  BEGIN
    result := Busy;
    IF openOwner = NIL THEN
      IF (LEN(storage) = 0) OR (LEN(storage) >= BufferSize) THEN
        openAddress := SYSTEM.ADR(storage); openSize := LEN(storage); result := OK
      ELSE result := Invalid
      END
    END
    RETURN result
  END SetOpenBuffer;

  PROCEDURE OpenLink(host: ARRAY OF CHAR; port, timeout: INTEGER; relay: BOOLEAN;
                     VAR c: Connection): INTEGER;
    VAR r: Request; text: ARRAY 256 OF CHAR;
      p: Link;
      id, result, peer: INTEGER;
  BEGIN c := 0; result := NotReady; peer := ListenerPeer();
    IF relay & listening THEN peer := -1 END;
    IF (port <= 0) OR (port > 65535) OR (timeout <= 0) THEN result := Invalid
    ELSIF configuring OR (listening & (peer = 0)) THEN result := Busy
    ELSIF ready THEN
      id := 0;
      WHILE (id < MaxLinks) & links[id].reserved DO INC(id) END;
      IF (id = MaxLinks) OR (generation > 7FFFFFF0H) THEN result := NoSlot
      ELSE
        r := New(open, timeout);
        IF r = NIL THEN result := Busy
        ELSE
          text := "AT+CIPSTART="; Number(text, id);
          Add(text, $2C22544350222C00$); (* ,"TCP", *)
          IF Quote(text, host) THEN
            Add(text, ","); Number(text, port);
            p := links[id];
            Reserve(p); p.handle := Handle(p);
            r.c := p; r.adr := peer; r.length := p.handle;
            SetCommand(text, r); result := Submit(r);
            IF result = OK THEN c := p.handle
            ELSIF (fault = OK) & (p.handle = r.length) THEN p.reserved := FALSE END
          ELSE result := Invalid END;
          r.task := NIL
        END
      END
    END
    RETURN result
  END OpenLink;

  PROCEDURE Open*(host: ARRAY OF CHAR; port, timeout: INTEGER; VAR c: Connection): INTEGER;
  BEGIN RETURN OpenLink(host, port, timeout, FALSE, c)
  END Open;

  PROCEDURE OpenRelay*(host: ARRAY OF CHAR; port, timeout: INTEGER; VAR c: Connection): INTEGER;
    (*Start or reestablish a child link even with no accepted upstream peer.*)
  BEGIN RETURN OpenLink(host, port, timeout, TRUE, c)
  END OpenRelay;

  PROCEDURE AttachReceiveBuffer*(c: Connection; VAR storage: ARRAY OF BYTE): INTEGER;
    (*Single optional larger ring. Caller owns storage until Close or Recover.*)
    VAR p: Link; result: INTEGER;
  BEGIN p := Find(c); result := Invalid;
    IF (p # NIL) & (LEN(storage) >= BufferSize) THEN
      IF fault # OK THEN result := fault
      ELSIF p.error # OK THEN result := p.error
      ELSIF (p = receiveOwner) & (receiveAddress = SYSTEM.ADR(storage)) &
            (receiveSize = LEN(storage)) & (p.reader = NIL) THEN result := OK
      ELSIF (receiveOwner # NIL) OR (p.reader # NIL) OR (p = openOwner) THEN result := Busy
      ELSE
        receiveAddress := SYSTEM.ADR(storage); receiveSize := LEN(storage);
        CopyRing(p, receiveAddress);
        receiveOwner := p; result := OK
      END
    END
    RETURN result
  END AttachReceiveBuffer;

  PROCEDURE Close*(c: Connection; timeout: INTEGER): INTEGER;
    VAR r: Request;
      p: Link;
      result: INTEGER;
  BEGIN result := Invalid; p := Find(c);
    IF (p # NIL) & (timeout > 0) THEN
      IF p.writing OR (p.reader # NIL) THEN result := Busy
      ELSIF fault # OK THEN result := fault
      ELSIF ~p.connected THEN p.reserved := FALSE; result := OK
      ELSE
        r := New(close, timeout);
        IF r = NIL THEN result := Busy
        ELSE
          p.writing := TRUE; r.c := p; r.handle := c;
          result := Submit(r); r.task := NIL;
          IF p.handle # c THEN result := Invalid
          ELSE
            p.writing := FALSE;
            (*The peer can close while the modem is processing CIPCLOSE.*)
            IF ((result = ATError) OR (result = Closed)) & ~p.connected & (fault = OK) THEN result := OK END;
            IF result = OK THEN p.reserved := FALSE END
          END
        END
      END
    END;
    IF result = OK THEN
      IF p = receiveOwner THEN receiveOwner := NIL END;
      IF p = openOwner THEN openOwner := NIL END
    END
    RETURN result
  END Close;

  PROCEDURE Send*(c: Connection; VAR data: ARRAY OF BYTE; length, timeout: INTEGER;
      VAR count: INTEGER): INTEGER;
    VAR r: Request;
      p: Link;
      result, deadline, chunk: INTEGER;
  BEGIN count := 0; result := Invalid; p := Find(c);
    IF (p # NIL) & (length >= 0) & (length <= LEN(data)) & (timeout > 0) THEN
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
            r.deadline := deadline; r.c := p; r.handle := c;
            r.adr := SYSTEM.ADR(data) + count; r.length := chunk;
            result := Submit(r);
            IF result = OK THEN INC(count, chunk) END;
            IF (p.handle # c) & (count < length) THEN result := Closed END;
            r.task := NIL
          END
        END;
        IF p.handle = c THEN p.writing := FALSE END
      END
    END
    RETURN result
  END Send;

  PROCEDURE HasInput*(c: Connection): BOOLEAN;
    VAR p: Link;
  BEGIN p := Find(c)
    RETURN (p = NIL) OR (p.count > 0) OR ~p.connected OR (p.error # OK)
  END HasInput;

  PROCEDURE Receive*(c: Connection; VAR data: ARRAY OF BYTE; maximum, timeout: INTEGER;
      VAR count: INTEGER): INTEGER;
    VAR deadline, result, address, size: INTEGER;
      p: Link; b: BYTE;
  BEGIN count := 0; result := Invalid; p := Find(c);
    IF (p # NIL) & (maximum > 0) & (maximum <= LEN(data)) & (timeout >= 0) THEN
      IF p.reader # NIL THEN result := Busy
      ELSE
        p.reader := O.CurTask; deadline := Timers.Time() + timeout;
        WHILE (p.handle = c) & (p.count = 0) & p.connected & (p.error = OK) &
            ((timeout = 0) OR (Timers.Time() - deadline < 0)) DO
          IF timeout = 0 THEN O.Suspend(0) ELSE O.After(deadline) END
        END;
        IF p.handle # c THEN result := Closed
        ELSE
          p.reader := NIL;
          IF p.error # OK THEN result := p.error
          ELSIF p.count > 0 THEN
            Ring(p, address, size);
            WHILE (count < maximum) & (p.count > 0) DO
              IF address # 0 THEN SYSTEM.GET(address+p.head, b); data[count] := b
              ELSE data[count] := p.buffer[p.head] END;
              p.head := (p.head + 1) MOD size; DEC(p.count); INC(count)
            END;
            result := OK
          ELSIF ~p.connected THEN result := Closed
          ELSE result := Timeout END
        END
      END
    END
    RETURN result
  END Receive;

  PROCEDURE Recover*(timeout: INTEGER): INTEGER;
    (*Caller MUST have externally reset/power-cycled the ESP and waited for boot.
      There is no safe in-band escape after a partial CIPSEND payload.*)
    VAR result, i: INTEGER;
      idle: BOOLEAN; p: Link;
  BEGIN result := Busy; idle := TRUE;
    FOR i := 0 TO MaxRequests - 1 DO
      IF requests[i].task # NIL THEN idle := FALSE END
    END;
    FOR i := 0 TO MaxLinks - 1 DO
      p := links[i];
      IF (p.reader # NIL) OR p.writing THEN idle := FALSE END
    END;
    IF timeout <= 0 THEN result := Invalid
    ELSIF (fault # OK) & idle & (acceptor = NIL) THEN
      FOR i := 0 TO MaxLinks - 1 DO
        links[i].reserved := FALSE
      END;
      lineLen := 0; remaining := 0; fault := OK; started := FALSE; receiveOwner := NIL; openOwner := NIL; listenerSize := 0;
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
    links[i].id := i; links[i].reserved := FALSE; links[i].reader := NIL; links[i].writing := FALSE
  END;
  FOR i := 0 TO MaxRequests - 1 DO requests[i].task := NIL END;
  first := NIL; last := NIL; current := NIL; ready := FALSE; started := FALSE;
  fault := OK; generation := 0; worker := NIL; acceptor := NIL;
  listening := FALSE; configuring := FALSE; lineLen := 0; remaining := 0; receiveOwner := NIL; openOwner := NIL; openSize := 0
END TCPNet.
