MODULE WebSocket;
  IMPORT HTTP, O := COberon, SYSTEM;

  CONST MaxMessage* = 1024; Text* = 1; Binary* = 2;
    Close = 8; Ping = 9; Pong = 10;
    IdleTime = 60000; FrameTime = 5000; MaxHeaders = 4096;
    Alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11";
    Switch = "HTTP/1.1 101 Switching Protocols";
    UpgradeLine = "Upgrade: websocket";
    ConnectionLine = "Connection: Upgrade";
    AcceptLine = "Sec-WebSocket-Accept: ";

  TYPE Handler* = PROCEDURE(opcode, length: INTEGER; VAR payload: ARRAY OF BYTE);
    Key = ARRAY 24 OF CHAR;

  VAR callback: Handler; owner: O.Task;
    active, writable: BOOLEAN;
    message: ARRAY MaxMessage OF BYTE;
    control: ARRAY 125 OF BYTE;
    tx: ARRAY MaxMessage + 4 OF BYTE;

  PROCEDURE BaseIndex(ch: CHAR): INTEGER;
    VAR n: INTEGER;
  BEGIN
    n := -1;
    IF (ch >= "A") & (ch <= "Z") THEN n := ORD(ch)-65
    ELSIF (ch >= "a") & (ch <= "z") THEN n := ORD(ch)-97+26
    ELSIF (ch >= "0") & (ch <= "9") THEN n := ORD(ch)-48+52
    ELSIF ch = "+" THEN n := 62
    ELSIF ch = "/" THEN n := 63
    END
    RETURN n
  END BaseIndex;

  PROCEDURE Append(VAR response: ARRAY OF CHAR; VAR n: INTEGER; text: ARRAY OF CHAR);
    VAR i: INTEGER;
  BEGIN
    i := 0;
    WHILE (i < LEN(text)) & (text[i] # 0X) DO
      response[n] := text[i]; INC(n); INC(i)
    END;
    response[n] := 0X
  END Append;

  PROCEDURE Encode(digest: ARRAY OF BYTE; alphabet: ARRAY OF CHAR; VAR text: ARRAY OF CHAR);
    VAR i, n, x: INTEGER;
  BEGIN
    i := 0; n := 0;
    WHILE i+2 < LEN(digest) DO
      x := LSL(digest[i],16) + LSL(digest[i+1],8) + digest[i+2];
      text[n] := alphabet[x DIV 262144]; text[n+1] := alphabet[x DIV 4096 MOD 64];
      text[n+2] := alphabet[x DIV 64 MOD 64]; text[n+3] := alphabet[x MOD 64];
      INC(i,3); INC(n,4)
    END;
    (*A SHA-1 digest has 20 bytes and thus ends with two bytes and one pad.*)
    x := LSL(digest[i],8) + digest[i+1];
    text[n] := alphabet[x DIV 1024]; text[n+1] := alphabet[x DIV 16 MOD 64];
    text[n+2] := alphabet[LSL(x MOD 16, 2)]; text[n+3] := "="; text[n+4] := 0X
  END Encode;

  PROCEDURE AcceptKey(key: Key; guid: ARRAY OF CHAR; VAR response: ARRAY OF CHAR);
    VAR w: ARRAY 16 OF INTEGER; hash: ARRAY 5 OF INTEGER;
      digest: ARRAY 20 OF BYTE; packed: ARRAY 128 OF BYTE;
      block, i, j, x, a, b, c, d, e, k, f, next: INTEGER;
      bs, cs, ds, bits: SET;
  BEGIN
    CLEAR(packed);
    FOR i := 0 TO LEN(key)-1 DO packed[i] := ORD(key[i]) END;
    FOR i := 0 TO 35 DO packed[24+i] := ORD(guid[i]) END;
    packed[60] := 128; packed[126] := 1; packed[127] := 224;
    hash[0] := 67452301H; hash[1] := 0EFCDAB89H; hash[2] := 98BADCFEH;
    hash[3] := 10325476H; hash[4] := 0C3D2E1F0H;
    FOR block := 0 TO 64 BY 64 DO
      FOR i := 0 TO 15 DO
        j := block+i*4;
        w[i] := LSL(packed[j],24)+LSL(packed[j+1],16)+LSL(packed[j+2],8)+packed[j+3]
      END;
      a := hash[0]; b := hash[1]; c := hash[2]; d := hash[3]; e := hash[4];
      FOR i := 0 TO 79 DO
        j := i MOD 16;
        IF i >= 16 THEN
          bits := SYSTEM.VAL(SET, w[(i-3) MOD 16]) / SYSTEM.VAL(SET, w[(i-8) MOD 16]) /
                  SYSTEM.VAL(SET, w[(i-14) MOD 16]) / SYSTEM.VAL(SET, w[j]);
          w[j] := ROR(SYSTEM.VAL(INTEGER, bits),31)
        END;
        bs := SYSTEM.VAL(SET,b); cs := SYSTEM.VAL(SET,c); ds := SYSTEM.VAL(SET,d);
        IF i < 20 THEN bits := bs*cs + (-bs)*ds; k := 5A827999H
        ELSIF i < 40 THEN bits := bs/cs/ds; k := 6ED9EBA1H
        ELSIF i < 60 THEN bits := bs*cs + bs*ds + cs*ds; k := 8F1BBCDCH
        ELSE bits := bs/cs/ds; k := 0CA62C1D6H
        END;
        f := SYSTEM.VAL(INTEGER,bits); x := w[j];
        next := ROR(a,27)+f+e+k+x;
        e := d; d := c; c := ROR(b,2); b := a; a := next
      END;
      INC(hash[0],a); INC(hash[1],b); INC(hash[2],c); INC(hash[3],d); INC(hash[4],e)
    END;
    FOR i := 0 TO 4 DO
      FOR j := 0 TO 3 DO digest[4*i+j] := ROR(hash[i],24-8*j) MOD 256 END
    END;
    Encode(digest, Alphabet, response)
  END AcceptKey;

  PROCEDURE Lower(c: CHAR): CHAR;
  BEGIN
    IF (c >= "A") & (c <= "Z") THEN c := CHR(ORD(c)+32) END
    RETURN c
  END Lower;

  PROCEDURE White(b: INTEGER): BOOLEAN;
  BEGIN RETURN (b = 32) OR (b = 9)
  END White;

  PROCEDURE HeaderByte(VAR budget: INTEGER): INTEGER;
    VAR b: INTEGER;
  BEGIN
    b := -1;
    IF budget > 0 THEN b := HTTP.ReadByte(); DEC(budget) END
    RETURN b
  END HeaderByte;

  PROCEDURE Contains(value, token: ARRAY OF CHAR): BOOLEAN;
    VAR i, j, start, end: INTEGER; found: BOOLEAN;
  BEGIN
    i := 0; found := FALSE;
    WHILE (value[i] # 0X) & ~found DO
      WHILE White(ORD(value[i])) DO INC(i) END;
      start := i;
      WHILE (value[i] # 0X) & (value[i] # ",") DO INC(i) END;
      end := i;
      WHILE (end > start) & White(ORD(value[end-1])) DO DEC(end) END;
      j := 0;
      WHILE (start+j < end) & (token[j] # 0X) &
            (Lower(value[start+j]) = token[j]) DO INC(j) END;
      found := (start+j = end) & (token[j] = 0X);
      IF value[i] = "," THEN INC(i) END
    END
    RETURN found
  END Contains;

  PROCEDURE Headers(VAR key: Key): INTEGER;
    VAR name: ARRAY 32 OF CHAR; value: ARRAY 256 OF CHAR;
      b, n, i, budget, status: INTEGER;
      host, upgrade, connection, version, versionOK, keyOK: BOOLEAN;
  BEGIN
    budget := MaxHeaders; status := 400;
    host := FALSE; upgrade := FALSE; connection := FALSE; version := FALSE;
    versionOK := FALSE; keyOK := FALSE; b := HeaderByte(budget);
    WHILE (b >= 0) & (b # 13) DO
      n := 0;
      WHILE (b > 32) & (b < 127) & (b # 58) DO
        IF n < LEN(name) THEN name[n] := Lower(CHR(b)); INC(n) END;
        b := HeaderByte(budget)
      END;
      IF (n = 0) OR (b # 58) THEN b := -1
      ELSE
        IF n < LEN(name) THEN name[n] := 0X ELSE name[0] := 0X END;
        b := HeaderByte(budget);
        WHILE White(b) DO b := HeaderByte(budget) END;
        n := 0;
        WHILE ((b >= 32) & (b < 127)) OR (b = 9) DO
          IF n < LEN(value) THEN value[n] := CHR(b); INC(n) END;
          b := HeaderByte(budget)
        END;
        IF (b # 13) OR (HeaderByte(budget) # 10) THEN b := -1
        ELSE
          IF n < LEN(value) THEN
            WHILE (n > 0) & White(ORD(value[n-1])) DO DEC(n) END;
            value[n] := 0X
          ELSE value[0] := 0X
          END;
          b := HeaderByte(budget);
          IF name = "host" THEN
            IF host OR (value[0] = 0X) THEN b := -1 ELSE host := TRUE END
          ELSIF name = "upgrade" THEN upgrade := upgrade OR Contains(value, "websocket")
          ELSIF name = "connection" THEN connection := connection OR Contains(value, "upgrade")
          ELSIF name = "sec-websocket-version" THEN
            IF version THEN b := -1
            ELSE version := TRUE; versionOK := value = "13"
            END
          ELSIF name = "sec-websocket-key" THEN
            IF keyOK OR (n # LEN(key)) OR (value[22] # "=") OR (value[23] # "=") THEN b := -1
            ELSE
              i := 0;
              WHILE (i < 22) & (BaseIndex(value[i]) >= 0) DO INC(i) END;
              IF (i # 22) OR (BaseIndex(value[21]) MOD 16 # 0) THEN b := -1
              ELSE
                FOR i := 0 TO LEN(key)-1 DO key[i] := value[i] END;
                keyOK := TRUE
              END
            END
          ELSIF (name = "transfer-encoding") OR
                ((name = "content-length") & (value # "0")) THEN b := -1
          END
        END
      END
    END;
    IF (b = 13) & (HeaderByte(budget) = 10) & host & upgrade & connection & keyOK & version THEN
      IF versionOK THEN status := 101 ELSE status := 426 END
    END
    RETURN status
  END Headers;

  PROCEDURE UTF8(data: ARRAY OF BYTE; first, length: INTEGER): BOOLEAN;
    VAR i, b, left, low, high: INTEGER; ok: BOOLEAN;
  BEGIN
    i := first; left := 0; low := 128; high := 191; ok := TRUE;
    WHILE (i < first+length) & ok DO
      b := data[i]; INC(i);
      IF left > 0 THEN
        ok := (b >= low) & (b <= high); DEC(left); low := 128; high := 191
      ELSIF b >= 128 THEN
        IF (b >= 194) & (b <= 223) THEN left := 1
        ELSIF (b >= 224) & (b <= 239) THEN
          left := 2;
          IF b = 224 THEN low := 160 ELSIF b = 237 THEN high := 159 END
        ELSIF (b >= 240) & (b <= 244) THEN
          left := 3;
          IF b = 240 THEN low := 144 ELSIF b = 244 THEN high := 143 END
        ELSE ok := FALSE
        END
      END
    END
    RETURN ok & (left = 0)
  END UTF8;

  PROCEDURE Frame(opcode: INTEGER; data: ARRAY OF BYTE; length: INTEGER): BOOLEAN;
    VAR offset, i: INTEGER;
  BEGIN
    tx[0] := 128+opcode;
    IF length < 126 THEN tx[1] := length; offset := 2
    ELSE tx[1] := 126; tx[2] := length DIV 256; tx[3] := length MOD 256; offset := 4
    END;
    FOR i := 0 TO length-1 DO tx[offset+i] := data[i] END;
    writable := HTTP.SendRaw(tx, offset+length)
    RETURN writable
  END Frame;

  PROCEDURE Send*(opcode: INTEGER; data: ARRAY OF BYTE; length: INTEGER): BOOLEAN;
    VAR ok: BOOLEAN;
  BEGIN
    ok := active & writable & (O.CurTask = owner) & (length >= 0) &
          (length <= LEN(data)) & (length <= MaxMessage) &
          ((opcode = Binary) OR ((opcode = Text) & UTF8(data, 0, length)));
    IF ok THEN ok := Frame(opcode, data, length) END
    RETURN ok
  END Send;

  PROCEDURE ReadPayload(VAR target: ARRAY OF BYTE; offset, length: INTEGER): BOOLEAN;
    VAR mask: ARRAY 4 OF INTEGER; i, b: INTEGER; ok: BOOLEAN;
  BEGIN
    i := 0; ok := TRUE;
    WHILE (i < 4) & ok DO
      mask[i] := HTTP.ReadByte(); ok := mask[i] >= 0; INC(i)
    END;
    i := 0;
    WHILE (i < length) & ok DO
      b := HTTP.ReadByte(); ok := b >= 0;
      IF ok THEN
        target[offset+i] := SYSTEM.VAL(INTEGER,
          SYSTEM.VAL(SET,b) / SYSTEM.VAL(SET,mask[i MOD 4]));
        INC(i)
      END
    END
    RETURN ok
  END ReadPayload;

  PROCEDURE CloseCode(code: INTEGER): BOOLEAN;
  BEGIN
    RETURN (((code >= 1000) & (code <= 1014)) & ((code < 1004) OR (code > 1006))) OR
           ((code >= 3000) & (code <= 4999))
  END CloseCode;

  PROCEDURE Frames(handler: Handler);
    VAR a, b, opcode, length, hi, lo, error, pending, used, closeStatus: INTEGER;
      final, running, sent: BOOLEAN;
  BEGIN
    running := TRUE; error := 0; pending := 0; used := 0;
    WHILE running & writable & (error = 0) DO
      HTTP.SetReadTimeout(IdleTime); a := HTTP.ReadByte();
      IF a < 0 THEN running := FALSE
      ELSE
        HTTP.SetReadTimeout(FrameTime);
        b := HTTP.ReadByte(); opcode := a MOD 16; final := a >= 128;
        IF b < 0 THEN running := FALSE
        ELSIF (a DIV 16 MOD 8 # 0) OR (b < 128) OR ((opcode > Binary) & (opcode < Close)) OR
              (opcode > Pong) THEN error := 1002
        ELSE
          length := b MOD 128;
          IF opcode >= Close THEN
            IF ~final OR (length > 125) THEN error := 1002 END
          ELSIF length = 126 THEN
            hi := HTTP.ReadByte(); lo := HTTP.ReadByte();
            IF (hi < 0) OR (lo < 0) THEN running := FALSE
            ELSE length := hi*256+lo; IF length < 126 THEN error := 1002 END
            END
          ELSIF length = 127 THEN
            hi := HTTP.ReadByte();
            IF hi < 0 THEN running := FALSE
            ELSIF hi >= 128 THEN error := 1002
            ELSE
              length := 0; lo := 0;
              WHILE (lo < 7) & (hi >= 0) DO
                IF length < 65536 THEN length := length*256+hi END;
                hi := HTTP.ReadByte(); INC(lo)
              END;
              IF hi < 0 THEN running := FALSE
              ELSE
                IF length < 65536 THEN length := length*256+hi END;
                IF length < 65536 THEN error := 1002 ELSE error := 1009 END
              END
            END
          END;
          IF running & (error = 0) THEN
            IF opcode >= Close THEN
              running := ReadPayload(control, 0, length);
              IF running THEN
                IF opcode = Close THEN
                  IF length = 1 THEN error := 1002
                  ELSIF length >= 2 THEN
                    closeStatus := control[0]*256+control[1];
                    IF ~CloseCode(closeStatus) THEN error := 1002
                    ELSIF ~UTF8(control, 2, length-2) THEN error := 1007
                    END
                  END;
                  IF error = 0 THEN sent := Frame(Close, control, length) END;
                  running := FALSE
                ELSIF opcode = Ping THEN running := Frame(Pong, control, length)
                END
              END
            ELSIF ((opcode = 0) & (pending = 0)) OR ((opcode # 0) & (pending # 0)) THEN error := 1002
            ELSIF length > MaxMessage-used THEN error := 1009
            ELSE
              IF opcode # 0 THEN pending := opcode END;
              running := ReadPayload(message, used, length);
              IF running THEN
                INC(used,length);
                IF final THEN
                  IF (pending = Text) & ~UTF8(message, 0, used) THEN error := 1007
                  ELSE handler(pending, used, message)
                  END;
                  pending := 0; used := 0
                END
              END
            END
          END
        END
      END;
      O.Pause
    END;
    IF writable & (error # 0) THEN
      control[0] := error DIV 256; control[1] := error MOD 256;
      sent := Frame(Close, control, 2)
    END
  END Frames;

  PROCEDURE Upgrade(): BOOLEAN;
    VAR key: Key; reply: ARRAY 160 OF CHAR; accept: ARRAY 29 OF CHAR;
      status, n: INTEGER; handled, sent: BOOLEAN;
  BEGIN
    handled := HTTP.request.path = "/ws";
    IF handled THEN
      status := Headers(key);
      IF status = 101 THEN
        AcceptKey(key, GUID, accept); n := 0;
        Append(reply,n,Switch); Append(reply,n,$0D0A00$);
        Append(reply,n,UpgradeLine); Append(reply,n,$0D0A00$);
        Append(reply,n,ConnectionLine); Append(reply,n,$0D0A00$);
        Append(reply,n,AcceptLine); Append(reply,n,accept); Append(reply,n,$0D0A0D0A00$);
        IF HTTP.StartRaw(reply) THEN
          owner := O.CurTask; active := TRUE; writable := TRUE; Frames(callback);
          active := FALSE; owner := NIL
        END
      ELSE
        IF status = 426 THEN
          n := 0; Append(reply,n,"HTTP/1.1 426 Upgrade Required"); Append(reply,n,$0D0A00$);
          Append(reply,n,"Sec-WebSocket-Version: 13"); Append(reply,n,$0D0A00$);
          Append(reply,n,"Content-Length: 0"); Append(reply,n,$0D0A00$);
          Append(reply,n,"Connection: close"); Append(reply,n,$0D0A0D0A00$);
          sent := HTTP.StartRaw(reply)
        ELSE HTTP.BeginHTML(400)
        END
      END
    END
    RETURN handled
  END Upgrade;

  PROCEDURE Register*(handler: Handler);
  BEGIN
    callback := handler;
    IF handler = NIL THEN HTTP.SetUpgrade(NIL) ELSE HTTP.SetUpgrade(Upgrade) END
  END Register;

BEGIN callback := NIL; owner := NIL; active := FALSE; writable := FALSE
END WebSocket.
