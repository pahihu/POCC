MODULE BootSlots;
  IMPORT SDCard, BootChain, SHA := SSHCrypto;

  CONST
    Boot* = 0; Application* = 1;
    Idle* = 0; Armed* = 1; Attempted* = 2; Healthy* = 3; Failed* = 4;
    Limit* = BootChain.Limit; SectorSize* = SDCard.SectorSize;
    SlotSize = Limit DIV SectorSize; Offset = 112; Slots = 4;
    MetaMagic = 314A4241H; KeyMagic = 314B4241H; FlatMagic = 3153464FH;
    BinMagic = 12345678H; Marker = 314D4241H;
    LengthOffset = 20; DigestOffset = LengthOffset + Slots*4;
    Fields = DigestOffset + Slots*32;
    CRCPolynomial = {5, 8, 9, 15, 19..21, 23, 24, 26, 27, 29..31};
    NameOffset = 36; NameSize = 64; ConfigSize = NameOffset + NameSize;

  TYPE
    Checkpoint* = PROCEDURE;
    Sector* = SDCard.Sector;
    Digest* = SHA.Bytes32;
    State* = RECORD
      magic, generation*, permanent*, phase*, staged*: INTEGER;
      length*: ARRAY Slots OF INTEGER;
      digest*: ARRAY Slots OF Digest
    END;

  VAR base, journal: INTEGER; state*: State; loaded*: BOOLEAN;
    buffer: Sector; checkpoint: Checkpoint;

  PROCEDURE SetCheckpoint*(p: Checkpoint);
  BEGIN checkpoint := p
  END SetCheckpoint;

  PROCEDURE Cooperate;
  BEGIN IF checkpoint # NIL THEN checkpoint END
  END Cooperate;

  PROCEDURE Word*(b: ARRAY OF BYTE; at: INTEGER): INTEGER;
    VAR i, n: INTEGER;
  BEGIN n := b[at+3]; IF n >= 128 THEN DEC(n, 256) END;
    FOR i := 2 TO 0 BY -1 DO n := 256*n + b[at+i] END
    RETURN n
  END Word;

  PROCEDURE PutWord(VAR b: ARRAY OF BYTE; at, n: INTEGER);
    VAR i: INTEGER;
  BEGIN FOR i := 0 TO 3 DO b[at+i] := n MOD 256; n := ASR(n, 8) END
  END PutWord;

  PROCEDURE CRC(data: ARRAY OF BYTE; length: INTEGER): INTEGER;
    VAR i, j, value, result: INTEGER; bits: SET; mix: BOOLEAN;
  BEGIN
    bits := {0..31};
    FOR i := 0 TO length - 1 DO
      value := data[i];
      FOR j := 0 TO 7 DO
        mix := 0 IN bits; IF ODD(value) THEN mix := ~mix END;
        bits := ROR(bits - {0}, 1);
        IF mix THEN bits := bits / CRCPolynomial END;
        value := value DIV 2
      END
    END;
    (*Convert the complemented bit set to a signed 32-bit word.*)
    result := ORD(31 IN bits) - 1;
    FOR i := 30 TO 0 BY -1 DO result := 2*result + ORD(~(i IN bits)) END
    RETURN result
  END CRC;

  PROCEDURE ValidSize(length: INTEGER): BOOLEAN;
  BEGIN RETURN (length >= 32) & (length <= Limit) & (length MOD 4 = 0)
  END ValidSize;

  PROCEDURE ValidHeader*(data: ARRAY OF BYTE; length: INTEGER): BOOLEAN;
    VAR branch, entry: INTEGER;
  BEGIN
    branch := Word(data, 0); entry := (branch MOD 1000000H + 1)*4
    RETURN ValidSize(length) & (ASR(branch,24) = -25) & (entry >= 32) & (entry < length) &
           (Word(data,8) = 0) & (Word(data,16) = length) & (Word(data,28) = BinMagic)
  END ValidHeader;

  PROCEDURE ReadPage(index: INTEGER; VAR d: State): BOOLEAN;
    VAR i, j, digest: INTEGER; ok: BOOLEAN;
  BEGIN
    SDCard.GetSector(base + index, buffer);
    ok := (Word(buffer, 0) = MetaMagic) & (CRC(buffer, Fields) = Word(buffer, Fields));
    IF ok THEN
      d.magic := MetaMagic; d.generation := Word(buffer, 4);
      d.permanent := Word(buffer, 8); d.phase := Word(buffer, 12);
      d.staged := Word(buffer, 16);
      FOR i := 0 TO Slots - 1 DO
        d.length[i] := Word(buffer, LengthOffset + 4*i);
        digest := DigestOffset + 32*i;
        FOR j := 0 TO 31 DO d.digest[i][j] := buffer[digest+j] END
      END;
      ok := (d.generation > 0) & (d.permanent >= 0) & (d.permanent < 2) &
            (d.phase >= Idle) & (d.phase <= Failed) & (d.staged >= 0) & (d.staged <= 3);
      FOR i := 0 TO Slots - 1 DO
        ok := ok & ((d.length[i] = 0) OR ValidSize(d.length[i]))
      END
    END
    RETURN ok
  END ReadPage;

  PROCEDURE Read*(): BOOLEAN;
    VAR d: State; ok: BOOLEAN; capacity: INTEGER;
  BEGIN
    loaded := FALSE;
    SDCard.GetSector(0, buffer); capacity := Word(buffer,12);
    IF (Word(buffer,0) = FlatMagic) & (Word(buffer,4) = 3) &
       (Word(buffer,8) = SectorSize) & (Word(buffer,32) = Marker) & (capacity >= 3) &
       (capacity <= 40000000H - Offset - 3 - SlotSize*Slots) THEN
      base := capacity + Offset;
      loaded := ReadPage(0, state); journal := 0;
      ok := ReadPage(1, d);
      IF ok & (~loaded OR (d.generation > state.generation)) THEN
        state := d; loaded := TRUE; journal := 1
      END
    END
    RETURN loaded
  END Read;

  PROCEDURE Save(): BOOLEAN;
    VAR i, j, digest, value, next, generation: INTEGER; d: State; ok, restored: BOOLEAN;
  BEGIN
    ok := loaded & (state.generation < 7FFFFFFFH);
    IF ok THEN
      INC(state.generation); generation := state.generation;
      next := 1-journal;
      FOR i := 0 TO SectorSize-1 DO buffer[i] := 0 END;
      PutWord(buffer, 0, MetaMagic); PutWord(buffer, 4, state.generation);
      PutWord(buffer, 8, state.permanent); PutWord(buffer, 12, state.phase);
      PutWord(buffer, 16, state.staged);
      FOR i := 0 TO Slots - 1 DO
        PutWord(buffer, LengthOffset + 4*i, state.length[i]);
        digest := DigestOffset + 32*i;
        FOR j := 0 TO 31 DO buffer[digest+j] := state.digest[i][j] END
      END;
      value := CRC(buffer, Fields); PutWord(buffer, Fields, value);
      SDCard.PutSector(base+next, buffer);
      ok := ReadPage(next, d) & (d.generation = generation) & (CRC(buffer, Fields) = value);
      IF ok THEN journal := next END
    END;
    IF ~ok THEN restored := Read() END
    RETURN ok
  END Save;

  PROCEDURE ReadConfig(): BOOLEAN;
  BEGIN
    SDCard.GetSector(base+2, buffer)
    RETURN (Word(buffer,0) = KeyMagic) & (Word(buffer,ConfigSize) = CRC(buffer,ConfigSize))
  END ReadConfig;

  PROCEDURE MatchesApplication(name: ARRAY OF CHAR): BOOLEAN;
    VAR i: INTEGER;
  BEGIN
    i := 0;
    IF loaded & ReadConfig() THEN
      WHILE (i < LEN(name)) & (i < NameSize) & (name[i] # 0X) &
            (ORD(name[i]) = buffer[NameOffset+i]) DO INC(i) END
    ELSE i := NameSize
    END
    RETURN (i > 0) & (i < LEN(name)) & (i < NameSize) & (name[i] = 0X) &
           (buffer[NameOffset+i] = 0)
  END MatchesApplication;

  PROCEDURE GetKey*(VAR key: Digest): BOOLEAN;
    VAR i: INTEGER; ok, nonzero: BOOLEAN;
  BEGIN
    ok := loaded; nonzero := FALSE;
    IF ok THEN
      ok := ReadConfig();
      IF ok THEN
        FOR i := 0 TO 31 DO key[i] := buffer[4+i]; nonzero := nonzero OR (key[i] # 0) END
      END
    END
    RETURN ok & nonzero
  END GetKey;

  PROCEDURE Address(slot: INTEGER): INTEGER;
  BEGIN RETURN base + 3 + slot*SlotSize
  END Address;

  PROCEDURE Verify(slot, length: INTEGER; expected: Digest): BOOLEAN;
    VAR hash: SHA.Hash; digest: Digest; i, left, n: INTEGER; ok: BOOLEAN;
  BEGIN
    ok := ValidSize(length);
    IF ok THEN
      i := Address(slot); left := length; SHA.Init(hash);
      WHILE (left > 0) & ok DO
        SDCard.GetSector(i, buffer);
        IF left = length THEN ok := ValidHeader(buffer, length) END;
        n := left; IF n > SectorSize THEN n := SectorSize END;
        SHA.Bytes(hash, buffer, n); DEC(left,n); INC(i); Cooperate
      END;
      SHA.Finish(hash,digest); ok := ok & SHA.EqualTag(digest,expected)
    END
    RETURN ok
  END Verify;

  PROCEDURE BeginStage*(kind: INTEGER): BOOLEAN;
    VAR target, mask: INTEGER; ok: BOOLEAN;
  BEGIN
    ok := loaded & (state.phase # Armed) & (state.phase # Attempted) &
          (kind >= Boot) & (kind <= Application);
    IF ok THEN
      target := (1-state.permanent)*2 + kind; mask := LSL(1,kind);
      IF ODD(state.staged DIV mask) THEN DEC(state.staged,mask) END;
      state.length[target] := 0; state.phase := Idle;
      ok := Save()
    END
    RETURN ok
  END BeginStage;

  PROCEDURE Write*(kind, index: INTEGER; VAR data: Sector);
  BEGIN
    ASSERT(loaded & (kind >= Boot) & (kind <= Application) & (index >= 0) & (index < SlotSize));
    ASSERT(state.phase = Idle);
    SDCard.PutSector(Address((1-state.permanent)*2+kind)+index,data)
  END Write;

  PROCEDURE EndStage*(kind, length: INTEGER; expected: Digest): BOOLEAN;
    VAR target: INTEGER; ok: BOOLEAN;
  BEGIN
    target := (1-state.permanent)*2 + kind;
    ok := loaded & (state.phase = Idle) & (kind >= Boot) & (kind <= Application);
    IF ok THEN
      ok := (state.length[target] = 0) & Verify(target,length,expected);
      IF ok THEN
        state.length[target] := length; state.digest[target] := expected;
        INC(state.staged,LSL(1,kind)); ok := Save()
      END
    END
    RETURN ok
  END EndStage;

  PROCEDURE Arm*(): BOOLEAN;
    VAR kind, src, dst, i, blocks: INTEGER; ok: BOOLEAN;
  BEGIN
    ok := loaded & (state.staged # 0) & ((state.phase = Idle) OR (state.phase = Failed));
    IF ok THEN
      FOR kind := Boot TO Application DO
        src := state.permanent*2+kind; dst := (1-state.permanent)*2+kind;
        IF ok & ~ODD(state.staged DIV LSL(1,kind)) THEN
          ok := Verify(src,state.length[src],state.digest[src]);
          IF ok THEN
            blocks := (state.length[src] + SectorSize-1) DIV SectorSize;
            FOR i := 0 TO blocks-1 DO
              SDCard.GetSector(Address(src)+i,buffer);
              SDCard.PutSector(Address(dst)+i,buffer); Cooperate
            END;
            state.length[dst] := state.length[src]; state.digest[dst] := state.digest[src]
          END
        END;
        ok := ok & Verify(dst,state.length[dst],state.digest[dst])
      END;
      IF ok THEN state.phase := Armed; ok := Save() ELSE ok := Read(); ok := FALSE END
    END
    RETURN ok
  END Arm;

  PROCEDURE Confirm*(): BOOLEAN;
    VAR ok: BOOLEAN;
  BEGIN
    ok := Read() & (state.phase = Attempted);
    IF ok THEN state.phase := Healthy; ok := Save() END
    RETURN ok
  END Confirm;

  PROCEDURE Swap*(): BOOLEAN;
    VAR candidate: INTEGER; ok: BOOLEAN;
  BEGIN
    candidate := (1-state.permanent)*2;
    ok := loaded & (state.phase = Healthy) &
          Verify(candidate,state.length[candidate],state.digest[candidate]) &
          Verify(candidate+1,state.length[candidate+1],state.digest[candidate+1]);
    IF ok THEN
      state.permanent := 1-state.permanent; state.phase := Idle; state.staged := 0;
      ok := Save()
    END
    RETURN ok
  END Swap;

  PROCEDURE StartBoot*;
    VAR slot, candidate: INTEGER; ok: BOOLEAN;
  BEGIN
    IF Read() THEN
      slot := state.permanent*2; ok := TRUE;
      IF state.phase = Armed THEN
        candidate := (1-state.permanent)*2;
        ok := Verify(candidate,state.length[candidate],state.digest[candidate]) &
              Verify(candidate+1,state.length[candidate+1],state.digest[candidate+1]);
        IF ok THEN
          state.phase := Attempted;
          ok := Save();
          IF ok THEN slot := candidate END
        ELSE state.phase := Failed; ok := Save()
        END
      ELSIF state.phase = Attempted THEN
        state.phase := Failed; ok := Save()
      END;
      IF ok & Verify(slot,state.length[slot],state.digest[slot]) THEN
        BootChain.Start(Address(slot),state.length[slot])
      END
    END
  END StartBoot;

  PROCEDURE StartApplication*(name: ARRAY OF CHAR);
    VAR slot: INTEGER;
  BEGIN
    IF Read() THEN
      slot := state.permanent*2+Application;
      IF state.phase = Attempted THEN slot := (1-state.permanent)*2+Application END;
      IF MatchesApplication(name) & Verify(slot,state.length[slot],state.digest[slot]) THEN
        BootChain.Start(Address(slot),state.length[slot])
      ELSIF state.phase = Attempted THEN BootChain.Reboot()
      END
    END
  END StartApplication;

  PROCEDURE Reboot*;
  BEGIN BootChain.Reboot()
  END Reboot;

  PROCEDURE Advance*(): BOOLEAN;
  BEGIN RETURN Save()
  END Advance;

BEGIN loaded := FALSE; checkpoint := NIL
END BootSlots.
