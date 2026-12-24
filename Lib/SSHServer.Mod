MODULE SSHServer;
  IMPORT TCPNet, O := COberon, Timers, C := SSHCrypto, A := AESCTR, F := FlatDir, D := FlatDrive;
  CONST
    Version = "SSH-2.0-ComsTime";
    HostAlgorithm = "ssh-ed25519";
    KexAlgorithm = "curve25519-sha256";
    Cipher = "aes128-ctr";
    MACAlgorithm = "hmac-sha2-256-etm@openssh.com";
    StrictClient = "kex-strict-c-v00@openssh.com";
    KexList = "curve25519-sha256,kex-strict-s-v00@openssh.com";
    PacketLimit = 8192; Window = 1024; MaxOutput = 512;
    Inactive = 0; UploadLine = 1; UploadBody = 2;
    DownloadStart = 3; DownloadAck = 4; DownloadBody = 5; DownloadFinal = 6;
    HandshakeTimeout = 120000; IdleTimeout = 300000; IOTimeout = 30000;
    Ready* = 0; NetworkError* = 1; ProtocolError* = 2; HostError* = 3;
    AuthError* = 4;
  TYPE
    Random* = PROCEDURE(VAR bytes: C.Bytes32): BOOLEAN;
    Sign* = PROCEDURE(hash: C.Bytes32; VAR signature: ARRAY OF BYTE): BOOLEAN;
    Auth* = PROCEDURE(user, password: ARRAY OF CHAR): BOOLEAN;
    Direction = RECORD
      aes: A.State;
      mac: C.Bytes32;
      sequence: INTEGER;
      encrypted: BOOLEAN
    END;
    Range = RECORD start, size: INTEGER END;
  VAR
    rx: ARRAY PacketLimit OF BYTE;
    tx: ARRAY 640 OF BYTE;
    chunk: ARRAY 256 OF BYTE;
    receiveRing: ARRAY 3072 OF BYTE;
    output: ARRAY MaxOutput OF BYTE;
    hostBlob: ARRAY 51 OF BYTE;
    signature: ARRAY 64 OF BYTE;
    versionIn: ARRAY 254 OF BYTE;
    input, dest: Direction;
    hash, transcript: C.Hash;
    work: C.Work;
    session, seed, qClient, qServer, shared, exchange, key, iv, tag, supplied: C.Bytes32;
    user: ARRAY 65 OF CHAR;
    password: ARRAY 129 OF CHAR;
    fileName: F.Name;
    file: F.File;
    random: Random; sign: Sign; auth: Auth;
    c: TCPNet.Connection;
    running, strict, channel, done, finish, closeSent, upload, created, committed: BOOLEAN;
    result*, pos, limit, outPos, head, tail, deadline, versionLen: INTEGER;
    remote, credit, maxChunk, outSize, outSent: INTEGER;
    state, headerLen, remaining, exitStatus: INTEGER;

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
        Send(outPos); INC(dest.sequence)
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
      IF (n < 6) OR (n > PacketLimit-36) THEN Fail(ProtocolError)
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
          INC(input.sequence); pad := rx[0];
          IF (pad < 4) OR (pad > n-2) THEN Fail(ProtocolError)
          ELSE limit := n-pad; pos := 1; kind := Take()
          END
        END
      END
    END
    RETURN kind
  END Packet;

  PROCEDURE Identify(text: ARRAY OF CHAR);
    VAR i, n, b: INTEGER;
  BEGIN
    i := 0; WHILE text[i] # 0X DO tx[i] := ORD(text[i]); INC(i) END;
    n := i; tx[i] := 13; tx[i+1] := 10; Send(n+2);
    deadline := Timers.Time()+IOTimeout; i := 0;
    REPEAT
      Get(versionIn, i, 1); b := versionIn[i];
      IF b # 10 THEN INC(i) END
    UNTIL (result # Ready) OR (i = LEN(versionIn)) OR (b = 10);
    IF (i < 9) OR (i = LEN(versionIn)) THEN Fail(ProtocolError)
    ELSIF result = Ready THEN
      IF versionIn[i-1] = 13 THEN DEC(i) ELSE Fail(ProtocolError) END;
      IF (versionIn[0] # 83) OR (versionIn[1] # 83) OR (versionIn[2] # 72) OR
         (versionIn[3] # 45) OR (versionIn[4] # 50) OR (versionIn[5] # 46) OR
         (versionIn[6] # 48) OR (versionIn[7] # 45) THEN Fail(ProtocolError) END
    END;
    versionLen := i
  END Identify;

  PROCEDURE HashVersion(text: ARRAY OF CHAR);
    VAR i: INTEGER;
  BEGIN
    i := 0; WHILE text[i] # 0X DO tx[i] := ORD(text[i]); INC(i) END;
    C.String(transcript, tx, i)
  END HashVersion;

  PROCEDURE WriteKex;
    VAR i, step: INTEGER;
  BEGIN
    C.Init(transcript); C.String(transcript, versionIn, versionLen); HashVersion(Version);
    WordAt(tx, 0, limit-1); C.Bytes(transcript, tx, 4);
    i := 1;
    WHILE i < limit DO
      step := limit-i; IF step > 512 THEN step := 512 END;
      C.Span(transcript, rx, i, step); INC(i, step); O.Pause
    END;
    IF ~random(seed) THEN Fail(HostError) END;
    Start(20); FOR i := 0 TO 15 DO B(seed[i]); seed[i] := 0 END;
    T(KexList); T(HostAlgorithm); T(Cipher); T(Cipher);
    T(MACAlgorithm); T(MACAlgorithm); T("none"); T("none");
    W(0); W(0); B(0); W(0);
    WordAt(tx, 0, outPos-5); C.Bytes(transcript, tx, 4);
    C.Span(transcript, tx, 5, outPos-5); Emit
  END WriteKex;

  PROCEDURE SetKeys(VAR direction: Direction; first: INTEGER);
  BEGIN
    C.Derive(hash, shared, exchange, session, CHR(first), iv);
    C.Derive(hash, shared, exchange, session, CHR(first+2), key); A.Init(direction.aes, key, iv);
    C.Derive(hash, shared, exchange, session, CHR(first+4), direction.mac);
    direction.encrypted := TRUE; direction.sequence := 0
  END SetKeys;

  PROCEDURE Kex(initial: BOOLEAN);
    VAR r: Range; kind, i, n: INTEGER; matches: BOOLEAN;
  BEGIN
    (*For rekey the peer's KEXINIT is already in rx. Sending our reply uses tx only.*)
    IF initial THEN kind := Packet(IOTimeout)
    ELSE kind := 20 END;
    (*Drain the client's possibly large KEXINIT before waiting on the UART provider.*)
    IF (result = Ready) & (kind = 20) THEN
      IF limit < 18 THEN Fail(ProtocolError)
      ELSE
        pos := 18; Field(r); matches := Has(r, KexAlgorithm);
        IF initial THEN strict := Has(r, StrictClient) & (input.sequence = 1) END;
        Field(r); matches := matches & Has(r, HostAlgorithm);
        FOR i := 0 TO 5 DO
          Field(r);
          IF i < 2 THEN matches := matches & Has(r, Cipher)
          ELSIF i < 4 THEN matches := matches & Has(r, MACAlgorithm)
          ELSE matches := matches & Has(r, "none")
          END
        END;
        Field(r); Field(r); i := Take(); n := U(); End;
        IF ~matches OR ~strict OR (i # 0) OR (n # 0) THEN Fail(ProtocolError) END
      END
    ELSE Fail(ProtocolError)
    END;
    IF result = Ready THEN
      WriteKex;
      kind := Packet(IOTimeout);
      IF kind # 30 THEN Fail(ProtocolError) ELSE Field(r); End;
        IF r.size # 32 THEN Fail(ProtocolError) END
      END;
      IF result = Ready THEN
        FOR i := 0 TO 31 DO qClient[i] := rx[r.start+i] END;
        IF ~random(seed) THEN Fail(HostError)
        ELSE
          C.PublicKey(work, seed, qServer, O.Pause);
          IF ~C.X25519(work, seed, qClient, shared, O.Pause) THEN Fail(ProtocolError) END;
          FOR i := 0 TO 31 DO seed[i] := 0 END
        END
      END
    END;
    IF result = Ready THEN
      C.String(transcript, hostBlob, LEN(hostBlob));
      C.String(transcript, qClient, 32); C.String(transcript, qServer, 32);
      C.Secret(transcript, shared); C.Finish(transcript, exchange);
      IF initial THEN session := exchange END;
      IF ~sign(exchange, signature) THEN Fail(HostError)
      ELSE
        Start(31); Blob(hostBlob, LEN(hostBlob)); Blob(qServer, 32);
        W(83); T(HostAlgorithm); Blob(signature, 64); Emit;
        Start(21); Emit; SetKeys(dest, ORD("B"));
        kind := Packet(IOTimeout);
        IF kind = 21 THEN End; SetKeys(input, ORD("A")) ELSE Fail(ProtocolError) END
      END
    END;
    FOR i := 0 TO 31 DO shared[i] := 0; key[i] := 0; iv[i] := 0 END
  END Kex;

  PROCEDURE Message(wait: INTEGER; channelMode: BOOLEAN): INTEGER;
    VAR kind, expire, left: INTEGER;
  BEGIN
    expire := Timers.Time()+wait;
    REPEAT
      left := expire-Timers.Time();
      IF left <= 0 THEN kind := -1; Fail(NetworkError)
      ELSE kind := Packet(left) END;
      IF kind = 20 THEN Kex(FALSE)
      ELSIF (kind = 1) & (result = Ready) THEN done := TRUE
      END
    (*After rekey, a download can resume without another client packet. *)
    UNTIL done OR (result # Ready) OR channelMode OR ((kind # 20) & (kind # 2) & (kind # 4));
    RETURN kind
  END Message;

  PROCEDURE CopyText(r: Range; VAR text: ARRAY OF CHAR): BOOLEAN;
    VAR i, b: INTEGER; valid: BOOLEAN;
  BEGIN
    valid := r.size < LEN(text); i := 0;
    WHILE valid & (i < r.size) DO
      b := rx[r.start+i];
      IF (b < 32) OR (b = 127) THEN valid := FALSE
      ELSE text[i] := CHR(b); INC(i)
      END
    END;
    text[i] := 0X
    RETURN valid
  END CopyText;

  PROCEDURE Authenticate;
    VAR r, u, m, p: Range;
      kind, change, attempt, expire, left, i: INTEGER; accepted: BOOLEAN;
  BEGIN
    kind := Message(IOTimeout, FALSE);
    IF ~done & (result = Ready) THEN
      Field(r); End;
      IF (kind # 5) OR ~Is(r, "ssh-userauth") THEN Fail(ProtocolError)
      ELSE Start(6); T("ssh-userauth"); Emit
      END
    END;
    attempt := 0; accepted := FALSE; expire := Timers.Time()+HandshakeTimeout;
    WHILE ~accepted & ~done & (result = Ready) DO
      left := expire-Timers.Time();
      IF left <= 0 THEN Fail(AuthError)
      ELSE
        kind := Message(left, FALSE);
        IF ~done & (result = Ready) THEN
          IF kind # 50 THEN Fail(ProtocolError)
          ELSE
            Field(u); Field(r); Field(m);
            IF ~Is(r, "ssh-connection") THEN Fail(ProtocolError)
            ELSIF Is(m, "password") THEN
              change := Take(); Field(p);
              IF change = 1 THEN Field(r) END;
              End;
              IF (result = Ready) & (change = 0) & CopyText(u, user) & CopyText(p, password) THEN
                accepted := auth(user, password)
              END;
              FOR i := 0 TO p.size-1 DO rx[p.start+i] := 0 END;
              FOR i := 0 TO LEN(password)-1 DO password[i] := 0X END
            END;
            IF accepted THEN Start(52); Emit
            ELSE
              IF ~Is(m, "none") THEN INC(attempt) END;
              Start(51); T("password"); B(0); Emit;
              IF attempt >= 3 THEN Fail(AuthError) END
            END
          END
        END
      END
    END
  END Authenticate;

  PROCEDURE Flush;
    VAR n, i: INTEGER;
  BEGIN
    WHILE (outSent < outSize) & (credit > 0) & (result = Ready) DO
      n := outSize-outSent;
      IF n > credit THEN n := credit END;
      IF n > maxChunk THEN n := maxChunk END;
      Start(94); W(remote); W(n);
      FOR i := 0 TO n-1 DO B(output[outSent+i]) END;
      Emit; DEC(credit, n); INC(outSent, n)
    END;
    IF outSent = outSize THEN outSent := 0; outSize := 0 END
  END Flush;

  PROCEDURE Credit(n: INTEGER);
  BEGIN
    IF (n < 0) OR (n > 1048576-credit) THEN credit := 1048576
    ELSE INC(credit, n)
    END
  END Credit;

  PROCEDURE SendByte(value: BYTE);
  BEGIN output[0] := value; outSent := 0; outSize := 1
  END SendByte;

  PROCEDURE TransferError;
    VAR text: ARRAY 20 OF CHAR; i: INTEGER;
  BEGIN
    text := "SCP transfer failed"; SendByte(2); i := 0;
    WHILE text[i] # 0X DO output[i+1] := ORD(text[i]); INC(i) END;
    output[i+1] := 10; outSize := i+2; finish := TRUE; exitStatus := 1
  END TransferError;

  PROCEDURE FileName(arg: Range): BOOLEAN;
    VAR i: INTEGER; b: BYTE; valid: BOOLEAN;
  BEGIN
    valid := (arg.size > 0) & (arg.size <= F.MaxName); i := 0;
    WHILE valid & (i < arg.size) DO
      b := rx[arg.start+i];
      valid := (b >= 65) & (b <= 90) OR (b >= 97) & (b <= 122) OR
               (b >= 48) & (b <= 57) OR (b = 95) OR (i > 0) & ((b = 45) OR (b = 46));
      fileName[i] := CHR(b); INC(i)
    END;
    fileName[i] := 0X
    RETURN valid & (fileName # "ssh.users")
  END FileName;

  PROCEDURE UploadHeader;
    VAR i, d: INTEGER; valid: BOOLEAN;
  BEGIN
    valid := (headerLen >= 9) & (output[0] = 67) & (output[5] = 32);
    FOR i := 1 TO 4 DO valid := valid & (output[i] >= 48) & (output[i] <= 55) END;
    remaining := 0; i := 6;
    WHILE valid & (i < headerLen) & (output[i] # 32) DO
      d := output[i]-48;
      valid := (d >= 0) & (d <= 9) & (remaining <= (F.MaxFileSize-d) DIV 10);
      IF valid THEN remaining := remaining*10+d END;
      INC(i)
    END;
    valid := valid & (i > 6) & (i+1 < headerLen);
    INC(i);
    WHILE valid & (i < headerLen) DO
      valid := (output[i] >= 32) & (output[i] < 127) & (output[i] # 47) & (output[i] # 92);
      INC(i)
    END;
    IF valid THEN
      F.Create(file, fileName); created := file.open;
      IF D.res = D.OK THEN state := UploadBody; SendByte(0)
      ELSE TransferError
      END
    ELSE TransferError
    END
  END UploadHeader;

  PROCEDURE ReceiveUpload(r: Range);
    VAR i, n, j: INTEGER;
  BEGIN
    i := 0;
    IF state = UploadLine THEN
      WHILE (i < r.size) & ~finish & (state = UploadLine) DO
        IF rx[r.start+i] = 10 THEN
          IF i+1 = r.size THEN UploadHeader ELSE TransferError END
        ELSIF headerLen = LEN(output) THEN TransferError
        ELSE output[headerLen] := rx[r.start+i]; INC(headerLen)
        END;
        INC(i)
      END
    ELSE
      WHILE (i < r.size) & (remaining > 0) & ~finish DO
        n := r.size-i; IF n > remaining THEN n := remaining END;
        IF n > LEN(output) THEN n := LEN(output) END;
        FOR j := 0 TO n-1 DO output[j] := rx[r.start+i+j] END;
        IF (F.Write(file, output, n) = n) & (D.res = D.OK) THEN
          DEC(remaining, n); INC(i, n)
        ELSE TransferError
        END
      END;
      IF (i < r.size) & ~finish THEN
        IF (i+1 = r.size) & (rx[r.start+i] = 0) THEN
          F.Close(file);
          IF D.res = D.OK THEN committed := TRUE; SendByte(0); finish := TRUE
          ELSE TransferError
          END
        ELSE TransferError
        END
      END
    END
  END ReceiveUpload;

  PROCEDURE DownloadHeader;
    VAR prefix: ARRAY 7 OF CHAR; digits: ARRAY 10 OF BYTE; n, i: INTEGER;
  BEGIN
    n := file.size; i := 0;
    REPEAT digits[i] := n MOD 10 + 48; INC(i); n := n DIV 10 UNTIL n = 0;
    prefix := "C0644 ";
    FOR n := 0 TO 5 DO output[n] := ORD(prefix[n]) END; outSize := 6;
    REPEAT DEC(i); output[outSize] := digits[i]; INC(outSize) UNTIL i = 0;
    output[outSize] := 32; INC(outSize); i := 0;
    WHILE fileName[i] # 0X DO output[outSize] := ORD(fileName[i]); INC(outSize); INC(i) END;
    output[outSize] := 10; INC(outSize)
  END DownloadHeader;

  PROCEDURE Pump;
    VAR n: INTEGER;
  BEGIN
    Flush;
    (*Give pending transport messages priority during a download, including rekey. *)
    WHILE (state = DownloadBody) & (outSize = 0) & (credit > 0) & ~finish & (result = Ready) &
          (head = tail) & ~TCPNet.HasInput(c) DO
      n := file.size-file.pos;
      IF n = 0 THEN SendByte(0); state := DownloadFinal
      ELSE
        IF n > LEN(output) THEN n := LEN(output) END;
        IF (F.Read(file, output, n) = n) & (D.res = D.OK) THEN outSize := n
        ELSE
          (*A header has already promised a byte count. End the stream on a read error.*)
          exitStatus := 1; finish := TRUE
        END
      END;
      Flush
    END
  END Pump;

  PROCEDURE InputData(r: Range);
  BEGIN
    IF (state = Inactive) OR (r.size > Window) THEN Fail(ProtocolError)
    ELSIF (r.size > 0) & ~finish THEN
      IF outSize # 0 THEN Fail(ProtocolError)
      ELSIF upload THEN ReceiveUpload(r)
      ELSIF (r.size # 1) OR (rx[r.start] # 0) THEN TransferError
      ELSIF state = DownloadStart THEN DownloadHeader; state := DownloadAck
      ELSIF state = DownloadAck THEN state := DownloadBody
      ELSIF state = DownloadFinal THEN finish := TRUE
      ELSE TransferError
      END
    END
  END InputData;

  PROCEDURE RequestChannel;
    VAR r, arg, prefix: Range; want, accepted: BOOLEAN; operation: BYTE;
  BEGIN
    Field(r); want := Take() = 1; accepted := FALSE;
    IF (state = Inactive) & ~finish & Is(r, "exec") THEN
      Field(arg); End;
      IF (result = Ready) & (arg.size > 7) THEN
        prefix.start := arg.start; prefix.size := 4;
        IF Is(prefix, "scp ") THEN
          INC(arg.start, 4); DEC(arg.size, 4);
          prefix.start := arg.start; prefix.size := 3;
          IF Is(prefix, "-v ") THEN INC(arg.start, 3); DEC(arg.size, 3) END;
          IF arg.size > 3 THEN
            prefix.start := arg.start;
            IF Is(prefix, "-t ") OR Is(prefix, "-f ") THEN
              operation := rx[arg.start+1];
              INC(arg.start, 3); DEC(arg.size, 3); accepted := FileName(arg)
            END
          END
        END
      END
    END;
    IF want THEN
      IF accepted THEN Start(99) ELSE Start(100) END;
      W(remote); Emit
    END;
    IF accepted & (result = Ready) THEN
      upload := operation = 116;
      IF upload THEN state := UploadLine; SendByte(0)
      ELSE
        state := DownloadStart; F.OpenExact(file, fileName);
        IF D.res # D.OK THEN TransferError END
      END
    END
  END RequestChannel;

  PROCEDURE OpenChannel;
    VAR kind: Range; id, win, max: INTEGER;
  BEGIN
    Field(kind); id := U(); win := U(); max := U();
    IF (result = Ready) & ~channel & Is(kind, "session") & (max # 0) THEN
      End; channel := TRUE; remote := id; credit := 0; Credit(win);
      maxChunk := 512; IF (max > 0) & (max < maxChunk) THEN maxChunk := max END;
      Start(91); W(remote); W(0); W(Window); W(Window); Emit
    ELSIF result = Ready THEN
      Start(92); W(id); W(1); T("session unavailable"); W(0); Emit
    END
  END OpenChannel;

  PROCEDURE Channels;
    VAR kind, v, wait: INTEGER; r: Range;
  BEGIN
    WHILE ~done & (result = Ready) DO
      Pump;
      IF finish & (outSent = outSize) & ~closeSent THEN
        Start(98); W(remote); T("exit-status"); B(0); W(exitStatus); Emit;
        Start(96); W(remote); Emit;
        Start(97); W(remote); Emit; closeSent := TRUE
      ELSE
        IF closeSent THEN wait := 5000 ELSE wait := IdleTimeout END;
        kind := Message(wait, TRUE);
        IF closeSent & (result = NetworkError) THEN result := Ready; done := TRUE END;
        IF ~done & (result = Ready) THEN
          IF kind = 80 THEN
            Field(r); IF Take() = 1 THEN Start(82); Emit END
          ELSIF kind = 90 THEN OpenChannel
          ELSIF (kind >= 93) & (kind <= 98) THEN
            v := U();
            IF ~channel OR (v # 0) THEN Fail(ProtocolError)
            ELSE
              CASE kind OF
                93: v := U(); End; Credit(v) |
                94: Field(r); End;
                    IF result = Ready THEN
                      InputData(r);
                      IF ~finish & (r.size > 0) THEN Start(93); W(remote); W(r.size); Emit END
                    END |
                95: Fail(ProtocolError) |
                96: End; IF ~finish THEN exitStatus := 1; finish := TRUE END |
                97: End;
                    IF ~closeSent THEN Start(97); W(remote); Emit END;
                    done := TRUE |
                98: RequestChannel
              END
            END
          ELSIF (kind # 20) & (kind # 2) & (kind # 4) THEN
            Start(3); W(input.sequence-1); Emit
          END
        END
      END
    END
  END Channels;

  PROCEDURE SetHost(public: C.Bytes32);
    VAR i: INTEGER;
  BEGIN
    outPos := 0; T(HostAlgorithm); Blob(public, 32);
    FOR i := 0 TO LEN(hostBlob)-1 DO hostBlob[i] := tx[i] END
  END SetHost;

  PROCEDURE Serve*(connection: TCPNet.Connection; public: C.Bytes32;
                   entropy: Random; signer: Sign; passwordOK: Auth);
    VAR i: INTEGER;
  BEGIN
    IF ~running THEN
      result := Ready;
      IF (entropy = NIL) OR (signer = NIL) OR (passwordOK = NIL) THEN Fail(HostError)
      ELSE
        running := TRUE; c := connection; random := entropy; sign := signer; auth := passwordOK;
        input.sequence := 0; input.encrypted := FALSE; dest.sequence := 0; dest.encrypted := FALSE;
        strict := FALSE; done := FALSE; finish := FALSE; closeSent := FALSE; channel := FALSE;
        state := Inactive; created := FALSE; committed := FALSE; F.Init(file);
        outSent := 0; outSize := 0; headerLen := 0; exitStatus := 0; head := 0; tail := 0; credit := 0;
        IF TCPNet.AttachReceiveBuffer(c, receiveRing) # TCPNet.OK THEN Fail(NetworkError)
        ELSE SetHost(public); Identify(Version)
        END;
        IF result = Ready THEN Kex(TRUE) END;
        IF result = Ready THEN Authenticate END;
        IF result = Ready THEN Channels END;
        IF file.open THEN F.Close(file) END;
        IF created & ~committed & ~file.open THEN F.Delete(fileName); D.Sync END;
        FOR i := 0 TO 31 DO
          input.mac[i] := 0; dest.mac[i] := 0; seed[i] := 0; session[i] := 0;
          shared[i] := 0; exchange[i] := 0; key[i] := 0; iv[i] := 0
        END;
        A.Clear(input.aes); A.Clear(dest.aes);
        FOR i := 0 TO LEN(rx)-1 DO rx[i] := 0 END;
        FOR i := 0 TO LEN(chunk)-1 DO chunk[i] := 0 END;
        FOR i := 0 TO LEN(output)-1 DO output[i] := 0 END;
        FOR i := 0 TO LEN(tx)-1 DO tx[i] := 0 END;
        running := FALSE
      END
    END
  END Serve;
BEGIN running := FALSE
END SSHServer.
