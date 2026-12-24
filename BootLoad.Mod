MODULE* BootLoad;
  (*GateMate RISC5 PROM. Compile with ORP Compile BootLoad.Mod/as.
    SDHC/SDXC only. The ORL binary follows the Flat v3 volume.*)
  IMPORT SYSTEM;
  CONST
    MT = 12; SP = 14; LNK = 15;
    ImageLimit = 01C000H; (*fixed serial/SD image layout*)
    LargeRAM = 800000H; Probe = LargeRAM - 4;
    BootWait = 10000; SerialIdle = 5000;
    timer = -64; rsData = -56; rsCtrl = -52;
    spiData = -48; spiCtrl = -44;
    Card = 1; Fast = 8; WordMode = 16;
    ACK = 10H; HEL = 2AH;
    FlatMagic = 3153464FH; BootMark = 0B007H; BinMagic = 12345678H;

  TYPE Word = POINTER TO RECORD value: INTEGER END;

  PROCEDURE* Send(x: BYTE);
  BEGIN REPEAT UNTIL SYSTEM.BIT(rsCtrl, 1); SYSTEM.PUT(rsData, x)
  END Send;

  PROCEDURE* Handshake(): BYTE;
    VAR start, now, beacon, left, ctrl, data: INTEGER; x: BYTE;
  BEGIN
    ctrl := rsCtrl; data := rsData;
    SYSTEM.GET(timer, start); now := start; beacon := start; x := 0;
    REPEAT
      IF now - beacon >= 0 THEN
        left := 20;
        REPEAT
          REPEAT UNTIL SYSTEM.BIT(ctrl, 1); SYSTEM.PUT(data, ORD("U")); DEC(left)
        UNTIL left = 0;
        INC(beacon, 2000)
      END;
      IF SYSTEM.BIT(ctrl, 0) THEN SYSTEM.GET(rsData, x) END;
      SYSTEM.GET(timer, now)
    UNTIL (x = HEL) OR (now - start >= BootWait)
    RETURN x
  END Handshake;

  PROCEDURE* Upload(): INTEGER;
    (*Register-only so incoming bytes can overwrite the PROM's temporary stack.*)
    VAR stage, left, addr, count, start, now, sum: INTEGER;
      x: BYTE;
  BEGIN
    stage := -1; left := 0; addr := 0; sum := 0;
    REPEAT
      SYSTEM.GET(timer, start); now := start;
      WHILE ~SYSTEM.BIT(rsCtrl, 0) & (now - start < SerialIdle) DO SYSTEM.GET(timer, now) END;
      IF now - start >= SerialIdle THEN addr := -1
      ELSE
        SYSTEM.GET(rsData, x);
        IF stage = -1 THEN
          IF x = 0 THEN stage := 0; left := 4 END  (*skip name and date*)
        ELSE
          IF left = 0 THEN
            count := x; left := count;
            IF count > ImageLimit - addr THEN addr := -1 END
          ELSE
            IF stage = 1 THEN SYSTEM.PUT(addr, x); INC(addr); INC(sum, x) END;
            DEC(left)
          END;
          IF left <= 0 THEN
            REPEAT UNTIL SYSTEM.BIT(rsCtrl, 1); SYSTEM.PUT(rsData, ACK);
            IF stage = 0 THEN stage := 1
            ELSE
              REPEAT UNTIL SYSTEM.BIT(rsCtrl, 1); SYSTEM.PUT(rsData, sum MOD 100H);
              IF count < 255 THEN stage := 2 END
            END
          END
        END
      END
    UNTIL (stage = 2) OR (addr < 0);
    SYSTEM.GET(16, left);
    IF addr # left THEN addr := -1 END
    RETURN addr
  END Upload;

  PROCEDURE* Cmd(n, arg, crc: INTEGER): INTEGER;
    (*An idle byte, the six command bytes, then up to 32 response bytes.
      For CMD17 also wait for the data token before switching to word mode.*)
    VAR i, x, ctrl, data: INTEGER;
  BEGIN
    ctrl := spiCtrl; data := spiData; i := -7;
    IF n = 17 THEN SYSTEM.PUT(ctrl, Card + Fast) END;
    REPEAT
      x := -1;
      IF i = -6 THEN x := 40H + n
      ELSIF i = -1 THEN x := crc
      ELSIF (i >= -5) & (i <= -2) THEN x := ROR(arg, -8 * (i + 2))
      END;
      SYSTEM.PUT(data, x); REPEAT UNTIL SYSTEM.BIT(ctrl, 0);
      SYSTEM.GET(spiData, x); INC(i)
    UNTIL (i = 32) OR ((i > 0) & (x < 80H));
    IF (n = 17) & (x = 0) THEN
      i := 60000;
      REPEAT
        SYSTEM.PUT(data, -1); REPEAT UNTIL SYSTEM.BIT(ctrl, 0);
        SYSTEM.GET(spiData, x); DEC(i)
      UNTIL (x # 0FFH) OR (i = 0)
    END
    RETURN x
  END Cmd;

  PROCEDURE* Clock(left: INTEGER);
    VAR data, ctrl: INTEGER;
  BEGIN
    ctrl := spiCtrl; data := spiData;
    REPEAT
      SYSTEM.PUT(data, -1); REPEAT UNTIL SYSTEM.BIT(ctrl, 0); DEC(left)
    UNTIL left = 0
  END Clock;

  PROCEDURE InitSD(): BOOLEAN;
    VAR x, retries: INTEGER;
  BEGIN
    SYSTEM.PUT(spiCtrl, 0); Clock(10);
    SYSTEM.PUT(spiCtrl, Card);
    x := -1;
    IF (Cmd(0, 0, 95H) = 1) & (Cmd(8, 1AAH, 87H) = 1) THEN
      Clock(4); retries := 10000;
      REPEAT
        x := Cmd(55, 0, -1); x := Cmd(41, 40000000H, -1);
        DEC(retries)
      UNTIL (x # 1) OR (retries = 0)
    END
    RETURN x = 0
  END InitSD;

  PROCEDURE* ReadBlock(dst: INTEGER): INTEGER;
    (*Register-only. The last block may overwrite the temporary stack.*)
    VAR stop, x, ctrl, data: INTEGER;
  BEGIN
    IF dst >= 0 THEN
      ctrl := spiCtrl; data := spiData;
      SYSTEM.PUT(ctrl, Card + Fast + WordMode); stop := dst + 512;
      REPEAT
        SYSTEM.PUT(data, -1); REPEAT UNTIL SYSTEM.BIT(ctrl, 0);
        SYSTEM.GET(spiData, x); SYSTEM.PUT(dst, x); INC(dst, 4)
      UNTIL dst = stop;
      SYSTEM.PUT(ctrl, Card + Fast);
      SYSTEM.PUT(data, -1); REPEAT UNTIL SYSTEM.BIT(ctrl, 0);
      SYSTEM.PUT(data, -1); REPEAT UNTIL SYSTEM.BIT(ctrl, 0);
      SYSTEM.PUT(ctrl, Fast);
      SYSTEM.PUT(data, -1); REPEAT UNTIL SYSTEM.BIT(ctrl, 0)
    END
    RETURN dst
  END ReadBlock;

  PROCEDURE* ImageLength(): INTEGER;
    VAR length, magic, dest: INTEGER;
  BEGIN
    SYSTEM.GET(16, length); SYSTEM.GET(28, magic); SYSTEM.GET(8, dest);
    IF (magic # BinMagic) OR (dest # 0) OR (length < 32) OR
       (length > ImageLimit) OR (length MOD 4 # 0) THEN length := 0
    END
    RETURN length
  END ImageLength;

  PROCEDURE* BootSector(): INTEGER;
    VAR x, version, mark, capacity: INTEGER;
  BEGIN
    SYSTEM.GET(0, x); SYSTEM.GET(4, version); SYSTEM.GET(28, mark);
    SYSTEM.GET(12, capacity);
    IF (x # FlatMagic) OR (version # 3) OR (mark # BootMark) OR
       (capacity < 3) OR (capacity > 40000000H - ImageLimit DIV 1024) THEN capacity := 0
    END
    RETURN capacity * 2
  END BootSector;

  PROCEDURE PrepareSD(): INTEGER;
    (*-2: failed. -1: the first block was the entire image.
      Otherwise return the address for the last block with its SPI read open.*)
    VAR src, dst, last: INTEGER;
  BEGIN
    dst := -2;
    IF InitSD() & (Cmd(17, 0, -1) = 0FEH) & (ReadBlock(0) > 0) THEN
      src := BootSector();
      IF (src # 0) & (Cmd(17, src, -1) = 0FEH) & (ReadBlock(0) > 0) THEN
        last := (ImageLength() - 1) DIV 512 * 512;
        IF last = 0 THEN dst := -1
        ELSIF last > 0 THEN
          dst := 512;
          WHILE (dst >= 0) & (dst <= last) DO
            INC(src);
            IF Cmd(17, src, -1) # 0FEH THEN dst := -2
            ELSIF dst = last THEN last := 0  (*the module body reads the last block*)
            ELSE dst := ReadBlock(dst)
            END
          END
        END
      END
    END;
    IF dst = -2 THEN SYSTEM.PUT(spiCtrl, 0) END
    RETURN dst
  END PrepareSD;

  PROCEDURE* SizeRAM;
    (*On BRAM the last PSRAM word selects the unpopulated eighth bank.
      This leaf can run after the image has overwritten the boot stack.*)
    VAR p: Word; saved, limit: INTEGER;
  BEGIN
    p := SYSTEM.VAL(Word, Probe);
    saved := p.value; limit := LargeRAM;
    p.value := limit;
    IF p.value # limit THEN limit := ImageLimit END;
    p.value := saved;
    SYSTEM.PUT(12, limit); SYSTEM.PUT(24, limit);
    SYSTEM.LDREG(SP, limit)
  END SizeRAM;

BEGIN
  SYSTEM.LDREG(SP, ImageLimit);
  SYSTEM.LDREG(MT, 20H);
  IF (Handshake() = HEL) & (Upload() > 0) & (ImageLength() > 0) THEN
    Send(ACK)
  ELSIF ReadBlock(PrepareSD()) < -1 THEN
    REPEAT UNTIL (Handshake() = HEL) & (Upload() > 0) & (ImageLength() > 0);
    Send(ACK)
  END;
  SizeRAM;
  SYSTEM.LDREG(LNK, 0)
END BootLoad.
