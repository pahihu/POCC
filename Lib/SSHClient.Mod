MODULE SSHClient;
  IMPORT TCPNet, O := COberon, Timers, C := SSHCrypto, A := AESCTR, Input, Out, VT100;
  CONST
    Version = "SSH-2.0-POCCClient";
    HostAlgorithm = "ssh-ed25519";
    KexAlgorithm = "curve25519-sha256";
    Cipher = "aes128-ctr";
    MACAlgorithm = "hmac-sha2-256-etm@openssh.com";
    StrictServer = "kex-strict-s-v00@openssh.com";
    KexList = "curve25519-sha256,kex-strict-c-v00@openssh.com";
    PacketLimit = 16384; Window = 4096; LocalChunk = 128; ExecWindow = 1024; ExecChunk = 512;
    IOTimeout = 30000; KexTimeout = 120000;
    KeyBytes = 64*1024*1024; KeyTime = 3600000;
    OK* = 0; NetworkError* = 1; ProtocolError* = 2; HostError* = 3;
    AuthError* = 4; SessionError* = 5; Busy* = 6; Invalid* = 7; KeyExpired* = 8;
    Ready = OK;
  TYPE
    Random* = PROCEDURE(VAR bytes: C.Bytes32): BOOLEAN;
    Verify* = PROCEDURE(public, digest: C.Bytes32; signature: ARRAY OF BYTE): BOOLEAN;
    Direction = RECORD
      aes: A.State;
      mac: C.Bytes32;
      sequence: INTEGER;
      encrypted: BOOLEAN
    END;
    Range = RECORD start, size: INTEGER END;
    Login* = RECORD
      host: ARRAY 201 OF CHAR;
      user: ARRAY 65 OF CHAR;
      password: ARRAY 129 OF CHAR;
      port: INTEGER;
      hostKey: C.Bytes32
    END;
    Stream* = RECORD
      data: ARRAY ExecWindow OF BYTE;
      first, count: INTEGER
    END;
    Transfer* = PROCEDURE(VAR stream: Stream): INTEGER;
  VAR
    rx: ARRAY PacketLimit-4 OF BYTE;
    tx: ARRAY 640 OF BYTE;
    chunk: ARRAY 256 OF BYTE;
    receiveRing: ARRAY PacketLimit+1024 OF BYTE;
    versionIn: ARRAY 255 OF BYTE;
    signature: ARRAY 64 OF BYTE;
    input, dest: Direction;
    hash, transcript: C.Hash;
    work: C.Work;
    session, seed, qClient, qServer, shared, exchange, key, iv, tag, supplied: C.Bytes32;
    pinned, public: C.Bytes32;
    random: Random; verify: Verify;
    c: TCPNet.Connection;
    running, connected, channel, closed, peerEOF: BOOLEAN;
    result, pos, limit, outPos, head, tail, deadline, versionLen: INTEGER;
    exitStatus*, remote, credit, maxChunk, allowance, window, traffic, keyStart: INTEGER;

  PROCEDURE Fail(code: INTEGER);
  BEGIN IF result = Ready THEN result := code END
  END Fail;

  PROCEDURE LoadWord(data: ARRAY OF BYTE; start: INTEGER): INTEGER;
    VAR i, value: INTEGER;
  BEGIN value := 0;
    FOR i := start TO start+3 DO value := LSL(value, 8) + data[i] END
    RETURN value
  END LoadWord;

  PROCEDURE WordAt(VAR data: ARRAY OF BYTE; at, value: INTEGER);
    VAR i: INTEGER;
  BEGIN FOR i := 3 TO 0 BY -1 DO data[at+i] := value MOD 256; value := ROR(value, 8) END
  END WordAt;

  PROCEDURE Get(VAR data: ARRAY OF BYTE; start, n: INTEGER);
    VAR count, i, left: INTEGER;
  BEGIN count := 0;
    WHILE (count < n) & (result = Ready) DO
      IF head = tail THEN
        left := deadline - Timers.Time();
        IF left <= 0 THEN Fail(NetworkError)
        ELSIF TCPNet.Receive(c, chunk, LEN(chunk), left, tail) # TCPNet.OK THEN Fail(NetworkError)
        ELSE head := 0
        END
      ELSE
        i := n-count; IF i > tail-head THEN i := tail-head END;
        WHILE i > 0 DO
          data[start+count] := chunk[head]; chunk[head] := 0; INC(head); INC(count); DEC(i)
        END
      END
    END
  END Get;

  PROCEDURE Send(n: INTEGER);
    VAR count: INTEGER;
  BEGIN
    IF result = Ready THEN
      IF (TCPNet.Send(c, tx, n, IOTimeout, count) # TCPNet.OK) OR (count # n) THEN Fail(NetworkError) END
    END
  END Send;

  PROCEDURE B(b: BYTE);
  BEGIN tx[outPos] := b; INC(outPos)
  END B;

  PROCEDURE W(value: INTEGER);
  BEGIN WordAt(tx, outPos, value); INC(outPos, 4)
  END W;

  PROCEDURE T(text: ARRAY OF CHAR);
    VAR i, n: INTEGER;
  BEGIN n := 0; WHILE (n < LEN(text)) & (text[n] # 0X) DO INC(n) END;
    W(n); FOR i := 0 TO n-1 DO B(ORD(text[i])) END
  END T;

  PROCEDURE Blob(data: ARRAY OF BYTE; n: INTEGER);
    VAR i: INTEGER;
  BEGIN W(n); FOR i := 0 TO n-1 DO B(data[i]) END
  END Blob;

  PROCEDURE Start(kind: BYTE);
  BEGIN outPos := 5; B(kind)
  END Start;

  PROCEDURE Crypt(VAR direction: Direction; VAR data: ARRAY OF BYTE; start, n: INTEGER);
    VAR step: INTEGER;
  BEGIN
    WHILE n > 0 DO
      step := n; IF step > 64 THEN step := 64 END;
      A.Apply(direction.aes, data, start, step);
      INC(start, step); DEC(n, step); O.Pause
    END
  END Crypt;

  PROCEDURE Emit;
    VAR pad, n, align, i: INTEGER;
  BEGIN
    IF result = Ready THEN
      IF dest.encrypted THEN align := 16; n := outPos-4 ELSE align := 8; n := outPos END;
      pad := align - n MOD align; IF pad < 4 THEN INC(pad, align) END;
      IF ~random(seed) THEN Fail(HostError)
      ELSE
        tx[4] := pad; FOR i := 0 TO pad-1 DO B(seed[i]); seed[i] := 0 END;
        n := outPos-4; WordAt(tx, 0, n);
        IF dest.encrypted THEN
          Crypt(dest, tx, 4, n);
          C.BeginMAC(hash, dest.mac, dest.sequence, n);
          C.Span(hash, tx, 4, n); C.FinishMAC(hash, dest.mac, tag);
          FOR i := 0 TO 31 DO B(tag[i]) END
        END;
        Send(outPos); INC(dest.sequence); INC(traffic, outPos)
      END
    END
  END Emit;

  PROCEDURE Take(): INTEGER;
    VAR b: INTEGER;
  BEGIN b := 0;
    IF pos < limit THEN b := rx[pos]; INC(pos) ELSE Fail(ProtocolError) END
    RETURN b
  END Take;

  PROCEDURE U(): INTEGER;
    VAR value: INTEGER;
  BEGIN value := 0;
    IF limit-pos >= 4 THEN value := LoadWord(rx, pos); INC(pos, 4) ELSE Fail(ProtocolError) END
    RETURN value
  END U;

  PROCEDURE Field(VAR r: Range);
  BEGIN
    r.size := U(); r.start := pos;
    IF (r.size < 0) OR (r.size > limit-pos) THEN r.size := 0; Fail(ProtocolError)
    ELSE INC(pos, r.size)
    END
  END Field;

  PROCEDURE Is(r: Range; text: ARRAY OF CHAR): BOOLEAN;
    VAR i: INTEGER;
  BEGIN i := 0;
    WHILE (i < r.size) & (i < LEN(text)) & (ORD(text[i]) = rx[r.start+i]) DO INC(i) END
    RETURN (i = r.size) & ((i = LEN(text)) OR (text[i] = 0X))
  END Is;

  PROCEDURE Has(list: Range; token: ARRAY OF CHAR): BOOLEAN;
    VAR item: Range; last: INTEGER; found: BOOLEAN;
  BEGIN item.start := list.start; last := list.start+list.size; found := FALSE;
    WHILE (item.start < last) & ~found DO
      item.size := 0;
      WHILE (item.start+item.size < last) & (rx[item.start+item.size] # 44) DO INC(item.size) END;
      found := Is(item, token); INC(item.start, item.size+1)
    END
    RETURN found
  END Has;

  PROCEDURE End;
  BEGIN IF pos # limit THEN Fail(ProtocolError) END
  END End;

  PROCEDURE Packet(wait: INTEGER): INTEGER;
    VAR i, step, n, pad, kind: INTEGER;
  BEGIN deadline := Timers.Time()+wait; pos := 0; limit := 0; kind := -1;
    Get(rx, 0, 4);
    IF result = Ready THEN
      n := LoadWord(rx, 0);
      IF (n < 6) OR (n > LEN(rx)-32) THEN Fail(ProtocolError)
      ELSIF input.encrypted & (n MOD 16 # 0) OR ~input.encrypted & ((n+4) MOD 8 # 0) THEN
        Fail(ProtocolError)
      ELSE
        Get(rx, 0, n);
        IF input.encrypted & (result = Ready) THEN
          Get(rx, n, 32);
          IF result = Ready THEN
            C.BeginMAC(hash, input.mac, input.sequence, n);
            i := 0;
            WHILE i < n DO
              step := n-i; IF step > 512 THEN step := 512 END;
              C.Span(hash, rx, i, step); INC(i, step); O.Pause
            END;
            C.FinishMAC(hash, input.mac, tag);
            FOR i := 0 TO 31 DO supplied[i] := rx[n+i] END;
            IF C.EqualTag(tag, supplied) THEN
              Crypt(input, rx, 0, n)
            ELSE Fail(ProtocolError)
            END
          END
        END;
        IF result = Ready THEN
          INC(input.sequence); INC(traffic, n+36); pad := rx[0];
          IF (pad < 4) OR (pad > n-2) THEN Fail(ProtocolError)
          ELSE limit := n-pad; pos := 1; kind := Take()
          END
        END
      END
    END
    RETURN kind
  END Packet;

  PROCEDURE SetKeys(VAR direction: Direction; first: INTEGER);
  BEGIN
    C.Derive(hash, shared, exchange, session, CHR(first), iv);
    C.Derive(hash, shared, exchange, session, CHR(first+2), key); A.Init(direction.aes, key, iv);
    C.Derive(hash, shared, exchange, session, CHR(first+4), direction.mac);
    direction.encrypted := TRUE; direction.sequence := 0
  END SetKeys;

  PROCEDURE CopyVersion(text: ARRAY OF CHAR): INTEGER;
    VAR i: INTEGER;
  BEGIN
    i := 0; WHILE text[i] # 0X DO tx[i] := ORD(text[i]); INC(i) END
    RETURN i
  END CopyVersion;

  PROCEDURE Identify;
    VAR i, b, lines: INTEGER; found: BOOLEAN;
  BEGIN
    i := CopyVersion(Version);
    tx[i] := 13; tx[i+1] := 10; Send(i+2);
    deadline := Timers.Time()+IOTimeout; lines := 0; found := FALSE;
    REPEAT
      i := 0;
      REPEAT
        Get(versionIn, i, 1); b := versionIn[i];
        IF b # 10 THEN INC(i) END
      UNTIL (result # Ready) OR (i = LEN(versionIn)) OR (b = 10);
      found := (i >= 4) & (versionIn[0] = 83) & (versionIn[1] = 83) &
               (versionIn[2] = 72) & (versionIn[3] = 45);
      INC(lines)
    UNTIL found OR (result # Ready) OR (lines = 32) OR (i = LEN(versionIn));
    IF ~found OR (i < 10) OR (i >= LEN(versionIn)) THEN Fail(ProtocolError)
    ELSIF (versionIn[4] # 50) OR (versionIn[5] # 46) OR (versionIn[6] # 48) OR
          (versionIn[7] # 45) OR (versionIn[i-1] # 13) THEN Fail(ProtocolError)
    ELSE
      versionLen := i-1;
      FOR i := 0 TO versionLen-1 DO
        IF (versionIn[i] < 32) OR (versionIn[i] >= 127) THEN Fail(ProtocolError) END
      END
    END
  END Identify;

  PROCEDURE WriteKex;
    VAR i: INTEGER;
  BEGIN
    C.Init(transcript);
    i := CopyVersion(Version);
    C.String(transcript, tx, i); C.String(transcript, versionIn, versionLen);
    IF ~random(seed) THEN Fail(HostError) END;
    Start(20); FOR i := 0 TO 15 DO B(seed[i]) END;
    T(KexList); T(HostAlgorithm); T(Cipher); T(Cipher);
    T(MACAlgorithm); T(MACAlgorithm); T("none"); T("none");
    W(0); W(0); B(0); W(0);
    WordAt(tx, 0, outPos-5); C.Bytes(transcript, tx, 4);
    C.Span(transcript, tx, 5, outPos-5); Emit
  END WriteKex;

  PROCEDURE ReadKex(initial: BOOLEAN);
    VAR r: Range; i, n, step: INTEGER; matches: BOOLEAN;
  BEGIN
    IF limit < 18 THEN Fail(ProtocolError)
    ELSE
      pos := 18; Field(r); matches := Has(r, KexAlgorithm);
      IF initial THEN matches := matches & Has(r, StrictServer) & (input.sequence = 1) END;
      Field(r); matches := matches & Has(r, HostAlgorithm);
      FOR i := 0 TO 5 DO
        Field(r);
        IF i < 2 THEN matches := matches & Has(r, Cipher)
        ELSIF i < 4 THEN matches := matches & Has(r, MACAlgorithm)
        ELSE matches := matches & Has(r, "none")
        END
      END;
      Field(r); Field(r); i := Take(); n := U(); End;
      IF ~matches OR (i # 0) OR (n # 0) THEN Fail(ProtocolError) END;
      WordAt(tx, 0, limit-1); C.Bytes(transcript, tx, 4);
      i := 1;
      WHILE i < limit DO
        step := limit-i; IF step > 512 THEN step := 512 END;
        C.Span(transcript, rx, i, step); INC(i, step); O.Pause
      END
    END
  END ReadKex;

  PROCEDURE AuthenticatedKey;
    VAR host, curve, sig, algorithm, value: Range; packetEnd, i: INTEGER;
  BEGIN
    Field(host); Field(curve); Field(sig); End; packetEnd := limit;
    IF (host.size # 51) OR (curve.size # 32) OR (sig.size # 83) THEN Fail(ProtocolError) END;
    IF result = OK THEN
      pos := host.start; limit := pos+host.size;
      Field(algorithm); Field(value); End;
      IF ~Is(algorithm, HostAlgorithm) OR (value.size # 32) THEN Fail(ProtocolError)
      ELSE
        FOR i := 0 TO 31 DO public[i] := rx[value.start+i]; qServer[i] := rx[curve.start+i] END;
        IF ~C.EqualTag(public, pinned) THEN Fail(HostError) END
      END;
      pos := sig.start; limit := pos+sig.size;
      Field(algorithm); Field(value); End;
      IF ~Is(algorithm, HostAlgorithm) OR (value.size # 64) THEN Fail(ProtocolError) END
    END;
    limit := packetEnd;
    IF result = OK THEN
      FOR i := 0 TO 63 DO signature[i] := rx[value.start+i] END;
      IF ~C.X25519(work, seed, qServer, shared, O.Pause) THEN Fail(ProtocolError)
      ELSE
        WordAt(tx, 0, host.size); C.Bytes(transcript, tx, 4);
        C.Span(transcript, rx, host.start, host.size);
        C.String(transcript, qClient, 32); C.String(transcript, qServer, 32);
        C.Secret(transcript, shared); C.Finish(transcript, exchange);
        IF ~verify(public, exchange, signature) THEN Fail(HostError) END
      END
    END
  END AuthenticatedKey;

  PROCEDURE Kex(initial: BOOLEAN);
    VAR kind, i: INTEGER;
  BEGIN
    (*A server-initiated rekey has already delivered KEXINIT in rx.*)
    WriteKex;
    IF initial THEN
      kind := Packet(KexTimeout);
      IF kind # 20 THEN Fail(ProtocolError) END
    END;
    IF result = OK THEN ReadKex(initial) END;
    IF result = OK THEN
      IF ~random(seed) THEN Fail(HostError)
      ELSE
        C.PublicKey(work, seed, qClient, O.Pause);
        (*Emit requests fresh padding, so preserve the ephemeral scalar separately.*)
        key := seed;
        Start(30); Blob(qClient, 32); Emit;
        seed := key;
        kind := Packet(KexTimeout);
        IF kind = 31 THEN AuthenticatedKey ELSE Fail(ProtocolError) END
      END
    END;
    IF result = OK THEN
      IF initial THEN session := exchange END;
      Start(21); Emit; SetKeys(dest, ORD("A"));
      kind := Packet(KexTimeout);
      IF kind = 21 THEN End; SetKeys(input, ORD("B")) ELSE Fail(ProtocolError) END;
      keyStart := Timers.Time(); traffic := 0
    END;
    FOR i := 0 TO 31 DO shared[i] := 0; seed[i] := 0; key[i] := 0; iv[i] := 0 END
  END Kex;

  PROCEDURE Recipient;
    VAR id: INTEGER;
  BEGIN id := U(); IF id # 0 THEN Fail(ProtocolError) END
  END Recipient;

  PROCEDURE Increase(amount: INTEGER);
  BEGIN
    (*Credit above 1 GiB cannot be consumed within our per-key traffic budget.*)
    IF amount < 0 THEN credit := 40000000H
    ELSIF amount > 40000000H-credit THEN credit := 40000000H
    ELSE INC(credit, amount)
    END
  END Increase;

  PROCEDURE Auxiliary(kind: INTEGER): BOOLEAN;
    VAR r: Range; flags, id: INTEGER; handled: BOOLEAN;
  BEGIN
    handled := TRUE;
    IF kind = 20 THEN Kex(FALSE)
    ELSIF kind = 1 THEN Fail(NetworkError)
    ELSIF (kind = 2) OR (kind = 4) THEN
      (*Ignore SSH_MSG_IGNORE and SSH_MSG_DEBUG.*)
    ELSIF kind = 80 THEN
      Field(r); flags := Take();
      IF flags = 1 THEN Start(82); Emit
      ELSIF flags # 0 THEN Fail(ProtocolError)
      END
    ELSIF kind = 90 THEN
      Field(r); id := U();
      IF result = OK THEN Start(92); W(id); W(1); T(""); T(""); Emit END
    ELSIF (kind = 93) & channel THEN
      Recipient; id := U(); End; IF result = OK THEN Increase(id) END
    ELSE handled := FALSE
    END
    RETURN handled
  END Auxiliary;

  PROCEDURE Next(): INTEGER;
    VAR kind, left, until: INTEGER; handled: BOOLEAN;
  BEGIN
    until := Timers.Time()+KexTimeout;
    REPEAT
      left := until-Timers.Time(); kind := -1; handled := FALSE;
      IF left <= 0 THEN Fail(NetworkError)
      ELSE
        IF left > IOTimeout THEN left := IOTimeout END;
        kind := Packet(left);
        IF result = OK THEN handled := Auxiliary(kind) END
      END
    UNTIL (result # OK) OR ~handled
    RETURN kind
  END Next;

  PROCEDURE Authenticate(user, password: ARRAY OF CHAR);
    VAR kind, i: INTEGER; r: Range;
  BEGIN
    Start(5); T("ssh-userauth"); Emit;
    kind := Next();
    IF kind = 6 THEN Field(r); End; IF ~Is(r, "ssh-userauth") THEN Fail(ProtocolError) END
    ELSE Fail(ProtocolError)
    END;
    IF result = OK THEN
      Start(50); T(user); T("ssh-connection"); T("password"); B(0); T(password); Emit;
      FOR i := 0 TO LEN(tx)-1 DO tx[i] := 0 END;
      REPEAT kind := Next() UNTIL (result # OK) OR (kind # 53);
      IF kind = 52 THEN End
      ELSIF (kind = 51) OR (kind = 60) THEN Fail(AuthError)
      ELSE Fail(ProtocolError)
      END
    END
  END Authenticate;

  PROCEDURE Request(name: ARRAY OF CHAR);
  BEGIN Start(98); W(remote); T(name); B(1)
  END Request;

  PROCEDURE Ack;
    VAR kind: INTEGER;
  BEGIN
    kind := Next();
    IF (kind = 99) OR (kind = 100) THEN
      Recipient; End; IF kind = 100 THEN Fail(SessionError) END
    ELSE Fail(ProtocolError)
    END
  END Ack;

  PROCEDURE OpenChannel(windowSize, sendChunk: INTEGER);
    VAR kind, n: INTEGER;
  BEGIN
    window := windowSize;
    Start(90); T("session"); W(0); W(window); W(window); Emit;
    kind := Next();
    IF kind = 91 THEN
      Recipient; remote := U(); n := U(); Increase(n); maxChunk := U(); End;
      IF maxChunk = 0 THEN Fail(ProtocolError)
      ELSIF (maxChunk < 0) OR (maxChunk > sendChunk) THEN maxChunk := sendChunk
      END;
      channel := result = OK; allowance := window
    ELSIF kind = 92 THEN Fail(SessionError)
    ELSE Fail(ProtocolError)
    END
  END OpenChannel;

  PROCEDURE OpenShell;
  BEGIN
    OpenChannel(Window, LocalChunk);
    IF result = OK THEN
      Request("pty-req"); T("vt100"); W(VT100.Columns); W(VT100.Rows); W(0); W(0);
      W(1); B(0); Emit; Ack
    END;
    IF result = OK THEN Request("shell"); Emit; Ack END
  END OpenShell;

  PROCEDURE Data(kind: INTEGER; VAR r: Range): INTEGER;
    VAR value: INTEGER;
  BEGIN
    Recipient;
    value := 0; IF kind = 95 THEN value := U() END;
    Field(r); End;
    IF peerEOF OR (r.size > allowance) THEN Fail(ProtocolError) END;
    IF result = OK THEN DEC(allowance, r.size) END
    RETURN value
  END Data;

  PROCEDURE Grant(buffered: INTEGER);
    VAR n: INTEGER;
  BEGIN
    IF (result = OK) & ~peerEOF & ~closed & (allowance <= window DIV 2) THEN
      n := window-allowance-buffered;
      IF n > 0 THEN Start(93); W(remote); W(n); Emit; INC(allowance, n) END
    END
  END Grant;

  PROCEDURE Incoming(kind: INTEGER);
    VAR r, name: Range; i, value, flags: INTEGER;
  BEGIN
    IF (kind = 94) OR (kind = 95) THEN
      value := Data(kind, r);
      IF result = OK THEN
        IF (kind = 94) OR (value = 1) THEN
          FOR i := 0 TO r.size-1 DO Out.Char(CHR(rx[r.start+i])) END
        END;
        Grant(0)
      END
    ELSIF kind = 96 THEN Recipient; End; peerEOF := TRUE
    ELSIF kind = 97 THEN
      Recipient; End; Start(97); W(remote); Emit; closed := TRUE
    ELSIF kind = 98 THEN
      Recipient; Field(name); flags := Take();
      IF Is(name, "exit-status") THEN exitStatus := U(); End
      ELSIF Is(name, "exit-signal") THEN
        Field(r); value := Take(); Field(r); Field(r); End;
        IF (value # 0) & (value # 1) THEN Fail(ProtocolError) END
      END;
      IF flags = 1 THEN
        IF Is(name, "exit-status") OR Is(name, "exit-signal") THEN Start(99) ELSE Start(100) END;
        W(remote); Emit
      ELSIF flags # 0 THEN Fail(ProtocolError)
      END
    ELSE Fail(ProtocolError)
    END
  END Incoming;

  PROCEDURE Terminal;
    VAR keyboard: ARRAY LocalChunk OF BYTE;
      kind, count, n, i: INTEGER; ch: CHAR;
      stop, handled, received: BOOLEAN;
  BEGIN
    stop := FALSE; count := 0;
    WHILE (result = OK) & ~closed & ~stop DO
      received := (head # tail) OR TCPNet.HasInput(c);
      IF received THEN
        kind := Packet(IOTimeout);
        IF result = OK THEN
          handled := Auxiliary(kind);
          IF ~handled THEN Incoming(kind) END
        END
      END;
      IF (result = OK) & ~closed THEN
        WHILE (count < LEN(keyboard)) & ~stop & (Input.Available() # 0) DO
          Input.Read(ch);
          IF ch = 1DX THEN stop := TRUE ELSE keyboard[count] := ORD(ch); INC(count) END
        END;
        n := count;
        IF n > maxChunk THEN n := maxChunk END;
        IF n > credit THEN n := credit END;
        IF (n > 0) & ~stop THEN
          Start(94); W(remote); Blob(keyboard, n); Emit; DEC(credit, n);
          DEC(count, n); FOR i := 0 TO count-1 DO keyboard[i] := keyboard[i+n] END
        ELSIF ~stop & ~received THEN O.Delay(1)
        END
      END;
      IF (traffic >= KeyBytes) OR (Timers.Time()-keyStart >= KeyTime) THEN Fail(KeyExpired) END
    END;
    IF stop & (result = OK) THEN
      Start(96); W(remote); Emit; Start(97); W(remote); Emit
    END;
    VT100.Reverse(FALSE); VT100.Wrap(TRUE)
  END Terminal;

  PROCEDURE LengthOK(text: ARRAY OF CHAR; maximum: INTEGER): BOOLEAN;
    VAR n: INTEGER;
  BEGIN
    n := 0; WHILE (n < LEN(text)) & (n <= maximum) & (text[n] # 0X) DO INC(n) END
    RETURN (n > 0) & (n <= maximum) & (n < LEN(text))
  END LengthOK;

  PROCEDURE CopyText(source: ARRAY OF CHAR; VAR target: ARRAY OF CHAR);
    VAR i: INTEGER;
  BEGIN
    i := 0;
    WHILE source[i] # 0X DO target[i] := source[i]; INC(i) END;
    target[i] := 0X
  END CopyText;

  PROCEDURE ClearLogin*(VAR login: Login);
  BEGIN CLEAR(login)
  END ClearLogin;

  PROCEDURE SetLogin*(VAR login: Login; host: ARRAY OF CHAR; port: INTEGER;
                     user, password: ARRAY OF CHAR; hostKey: C.Bytes32): BOOLEAN;
    VAR valid: BOOLEAN;
  BEGIN
    ClearLogin(login);
    valid := LengthOK(host, 200) & LengthOK(user, 64) & LengthOK(password, 128) &
             (port > 0) & (port <= 65535);
    IF valid THEN
      CopyText(host, login.host); CopyText(user, login.user); CopyText(password, login.password);
      login.port := port; login.hostKey := hostKey
    END
    RETURN valid
  END SetLogin;

  PROCEDURE ExecPacket(VAR stream: Stream);
    VAR kind, i, at, ignored: INTEGER; r: Range;
  BEGIN
    kind := Next();
    IF result = OK THEN
      IF (kind = 94) OR (kind = 95) THEN
        ignored := Data(kind, r);
        IF (result = OK) & (kind = 94) THEN
          IF r.size > ExecWindow-stream.count THEN Fail(ProtocolError)
          ELSE
            at := (stream.first+stream.count) MOD ExecWindow;
            FOR i := 0 TO r.size-1 DO
              stream.data[at] := rx[r.start+i]; at := (at+1) MOD ExecWindow
            END;
            INC(stream.count, r.size)
          END
        END;
        Grant(stream.count)
      ELSE Incoming(kind)
      END;
      IF (traffic >= KeyBytes) OR (Timers.Time()-keyStart >= KeyTime) THEN Fail(KeyExpired) END
    END
  END ExecPacket;

  PROCEDURE Read*(VAR stream: Stream; VAR data: ARRAY OF BYTE; n: INTEGER): INTEGER;
    VAR done: INTEGER;
  BEGIN
    done := 0;
    IF (n < 0) OR (n > LEN(data)) THEN Fail(Invalid) END;
    WHILE (done < n) & (result = OK) & ((stream.count > 0) OR ~peerEOF & ~closed) DO
      IF stream.count = 0 THEN ExecPacket(stream)
      ELSE
        WHILE (done < n) & (stream.count > 0) DO
          data[done] := stream.data[stream.first]; INC(done);
          stream.first := (stream.first+1) MOD ExecWindow; DEC(stream.count)
        END;
        Grant(stream.count)
      END
    END
    RETURN done
  END Read;

  PROCEDURE Write*(VAR stream: Stream; data: ARRAY OF BYTE; n: INTEGER): BOOLEAN;
    VAR at, count, i: INTEGER;
  BEGIN
    at := 0;
    IF (n < 0) OR (n > LEN(data)) THEN Fail(Invalid) END;
    WHILE (at < n) & (result = OK) & ~closed DO
      IF (credit = 0) OR (head # tail) OR TCPNet.HasInput(c) THEN ExecPacket(stream) END;
      IF (result = OK) & ~closed & (credit > 0) THEN
        count := n-at;
        IF count > maxChunk THEN count := maxChunk END;
        IF count > credit THEN count := credit END;
        Start(94); W(remote); W(count);
        FOR i := at TO at+count-1 DO B(data[i]) END;
        Emit; DEC(credit, count); INC(at, count)
      END
    END
    RETURN (result = OK) & ~closed & (at = n)
  END Write;

  PROCEDURE Connect(host: ARRAY OF CHAR; port: INTEGER; user, password: ARRAY OF CHAR;
                    hostKey: C.Bytes32; entropy: Random; verifier: Verify): INTEGER;
    VAR outcome: INTEGER;
  BEGIN
    outcome := OK;
    IF running THEN outcome := Busy
    ELSIF (O.CurTask = NIL) OR (entropy = NIL) OR (verifier = NIL) OR
          ~LengthOK(host, 200) OR ~LengthOK(user, 64) OR ~LengthOK(password, 128) OR
          (port <= 0) OR (port > 65535) THEN outcome := Invalid
    ELSE
      running := TRUE; result := OK; random := entropy; verify := verifier; pinned := hostKey;
      input.sequence := 0; dest.sequence := 0; input.encrypted := FALSE; dest.encrypted := FALSE;
      head := 0; tail := 0; traffic := 0; credit := 0; exitStatus := -1;
      channel := FALSE; closed := FALSE; peerEOF := FALSE;
      connected := TCPNet.Open(host, port, IOTimeout, c) = TCPNet.OK;
      IF ~connected THEN Fail(NetworkError)
      ELSIF TCPNet.AttachReceiveBuffer(c, receiveRing) # TCPNet.OK THEN Fail(NetworkError)
      ELSE
        Identify;
        IF result = OK THEN Kex(TRUE) END;
        IF result = OK THEN Authenticate(user, password) END
      END
    END
    RETURN outcome
  END Connect;

  PROCEDURE Disconnect(): INTEGER;
    VAR i, status: INTEGER;
  BEGIN
    IF connected THEN
      status := TCPNet.Close(c, IOTimeout);
      IF (status # TCPNet.OK) & (status # TCPNet.Invalid) THEN Fail(NetworkError) END
    END;
    A.Clear(input.aes); A.Clear(dest.aes);
    FOR i := 0 TO 31 DO input.mac[i] := 0; dest.mac[i] := 0; session[i] := 0; seed[i] := 0 END;
    random := NIL; verify := NIL; running := FALSE
    RETURN result
  END Disconnect;

  PROCEDURE Exec*(login: Login; entropy: Random; verifier: Verify;
                  command: ARRAY OF CHAR; transfer: Transfer; VAR stream: Stream): INTEGER;
    VAR outcome: INTEGER;
  BEGIN
    IF ~LengthOK(command, 500) OR (transfer = NIL) THEN outcome := Invalid
    ELSE
      outcome := Connect(login.host, login.port, login.user, login.password, login.hostKey,
                         entropy, verifier);
      IF outcome = OK THEN
        stream.first := 0; stream.count := 0;
        IF result = OK THEN OpenChannel(ExecWindow, ExecChunk) END;
        IF result = OK THEN Request("exec"); T(command); Emit; Ack END;
        IF result = OK THEN
          Fail(transfer(stream));
          IF (result = OK) & ~closed THEN Start(96); W(remote); Emit END;
          WHILE (result = OK) & ~closed & (stream.count = 0) DO ExecPacket(stream) END;
          IF stream.count # 0 THEN Fail(ProtocolError) END;
          IF exitStatus # 0 THEN Fail(SessionError) END
        END;
        outcome := Disconnect()
      END
    END
    RETURN outcome
  END Exec;

  PROCEDURE Run*(host: ARRAY OF CHAR; port: INTEGER; user, password: ARRAY OF CHAR;
                 hostKey: C.Bytes32; entropy: Random; verifier: Verify): INTEGER;
    VAR outcome: INTEGER;
  BEGIN
    outcome := Connect(host, port, user, password, hostKey, entropy, verifier);
    IF outcome = OK THEN
      IF result = OK THEN OpenShell END;
      IF result = OK THEN Terminal END;
      outcome := Disconnect()
    END
    RETURN outcome
  END Run;
BEGIN running := FALSE; exitStatus := -1
END SSHClient.
