MODULE LZ77;
  IMPORT Drive := FlatDrive, Raw := FlatDir, FlatFiles, SYSTEM;

  CONST
    OK* = 0; Closed* = 1; BadArgument* = 2; IOError* = 3;
    Corrupt* = 4; TooLarge* = 5; Busy* = 6;
    Window* = 2048; MaxMatch = 130; MinMatch = 4; Modulus = 65521;
    Version = 1; End = -1;

  VAR
    res*: INTEGER;
    status: INTEGER;
    active: BOOLEAN;
    history: ARRAY Window OF BYTE;
    last: ARRAY 256 OF INTEGER;
    look, input, output: ARRAY 256 OF BYTE;
    literals: ARRAY 128 OF BYTE;
    head, ready, inPos, inSize, outSize, litSize, total, sum, check: INTEGER;

  PROCEDURE Flush(VAR dest: FlatFiles.File);
    VAR written: INTEGER;
  BEGIN
    IF (status = OK) & (outSize > 0) THEN
      written := Raw.Write(dest, output, outSize);
      IF Drive.res = Drive.TooLarge THEN status := TooLarge
      ELSIF (written # outSize) OR (Drive.res # Drive.OK) THEN status := IOError
      ELSE outSize := 0
      END
    END
  END Flush;

  PROCEDURE Put(VAR dest: FlatFiles.File; value: INTEGER);
  BEGIN
    IF status = OK THEN
      output[outSize] := value; INC(outSize);
      IF outSize = LEN(output) THEN Flush(dest) END
    END
  END Put;

  PROCEDURE Get(VAR source: FlatFiles.File): INTEGER;
    VAR n, b: INTEGER;
  BEGIN
    b := End;
    IF status = OK THEN
      IF (inPos = inSize) & (source.pos < source.size) THEN
        n := source.size-source.pos;
        IF n > LEN(input) THEN n := LEN(input) END;
        inSize := Raw.Read(source, input, n); inPos := 0;
        IF (inSize # n) OR (Drive.res # Drive.OK) THEN status := IOError END
      END;
      IF (status = OK) & (inPos < inSize) THEN b := input[inPos]; INC(inPos) END
    END
    RETURN b
  END Get;

  PROCEDURE Required(VAR source: FlatFiles.File): INTEGER;
    VAR b: INTEGER;
  BEGIN
    b := Get(source);
    IF (b = End) & (status = OK) THEN status := Corrupt END
    RETURN b
  END Required;

  PROCEDURE Same(VAR a, b: FlatFiles.File): BOOLEAN;
  BEGIN
    RETURN (SYSTEM.ADR(a) = SYSTEM.ADR(b)) OR
      ((a.sector >= 0) & (a.sector = b.sector) & (a.slot = b.slot)) OR
      ((a.head # 0) & (a.head = b.head))
  END Same;

  PROCEDURE Begin(VAR dest, source: FlatFiles.File): BOOLEAN;
  BEGIN
    IF ~dest.open OR ~source.open THEN status := Closed
    ELSIF ~Drive.mounted THEN status := IOError
    ELSIF (dest.pos # dest.size) OR Same(dest, source) THEN status := BadArgument
    ELSE
      status := OK; active := TRUE;
      head := 0; ready := 0; litSize := 0; inPos := 0; inSize := 0;
      outSize := 0; total := 0; sum := 1; check := 0
    END
    RETURN status = OK
  END Begin;

  PROCEDURE Finish(VAR dest, source: FlatFiles.File);
    VAR pos: INTEGER;
  BEGIN
    Flush(dest);
    pos := source.pos-(inSize-inPos)-ready;
    IF pos # source.pos THEN
      Raw.Seek(source, pos);
      IF (status = OK) & (Drive.res # Drive.OK) THEN status := IOError END
    END;
    active := FALSE
  END Finish;

  PROCEDURE Header(VAR file: FlatFiles.File; magic: ARRAY OF CHAR; write: BOOLEAN;
      VAR size: INTEGER);
    VAR i, b: INTEGER;
  BEGIN
    FOR i := 0 TO 3 DO
      IF write THEN Put(file, ORD(magic[i]))
      ELSE
        b := Required(file);
        IF (status = OK) & (b # ORD(magic[i])) THEN status := Corrupt END
      END
    END;
    IF write THEN
      Put(file, Version);
      FOR i := 0 TO 3 DO Put(file, ROR(size, i*8) MOD 256) END
    ELSE
      b := Required(file);
      IF (status = OK) & (b # Version) THEN status := Corrupt END;
      size := 0; i := 0;
      WHILE (i < 4) & (status = OK) DO
        b := Required(file);
        IF status = OK THEN
          IF (i = 3) & (b >= 128) THEN status := Corrupt
          ELSE size := size+LSL(b, i*8); INC(i)
          END
        END
      END
    END
  END Header;

  PROCEDURE Remember(value: INTEGER);
  BEGIN
    history[total MOD Window] := value; INC(total);
    INC(sum, value); IF sum >= Modulus THEN DEC(sum, Modulus) END;
    INC(check, sum); IF check >= Modulus THEN DEC(check, Modulus) END
  END Remember;

  PROCEDURE WriteWord(VAR dest: FlatFiles.File; n: INTEGER);
  BEGIN Put(dest, n MOD 256); Put(dest, n DIV 256)
  END WriteWord;

  PROCEDURE ReadWord(VAR source: FlatFiles.File): INTEGER;
    VAR lo, hi: INTEGER;
  BEGIN lo := Required(source); hi := Required(source)
    RETURN lo+256*hi
  END ReadWord;

  PROCEDURE Fill(VAR source: FlatFiles.File);
    VAR b: INTEGER;
  BEGIN
    b := 0;
    WHILE (status = OK) & (ready < MaxMatch+2) & (b # End) DO
      b := Get(source);
      IF b # End THEN look[(head+ready) MOD LEN(look)] := b; INC(ready) END
    END
  END Fill;

  PROCEDURE Hash(): INTEGER;
    VAR a, b, c: INTEGER;
  BEGIN
    a := look[head]; b := look[(head+1) MOD LEN(look)];
    c := look[(head+2) MOD LEN(look)]
    RETURN (a*31+b*17+c) MOD LEN(last)
  END Hash;

  PROCEDURE Match(VAR distance: INTEGER): INTEGER;
    VAR candidate, n, b, limit: INTEGER; equal: BOOLEAN;
  BEGIN
    n := 0;
    IF ready >= MinMatch THEN
      candidate := last[Hash()]; distance := total-candidate;
      IF (candidate >= 0) & (distance <= Window) THEN
        limit := ready; IF limit > MaxMatch THEN limit := MaxMatch END;
        equal := TRUE;
        WHILE (n < limit) & equal DO
          IF n < distance THEN b := history[(candidate+n) MOD Window]
          ELSE b := look[(head+n-distance) MOD LEN(look)]
          END;
          equal := b = look[(head+n) MOD LEN(look)];
          IF equal THEN INC(n) END
        END
      END
    END
    RETURN n
  END Match;

  PROCEDURE Consume(n: INTEGER);
    VAR i: INTEGER;
  BEGIN
    FOR i := 1 TO n DO
      IF ready >= 3 THEN last[Hash()] := total END;
      Remember(look[head]); head := (head+1) MOD LEN(look); DEC(ready)
    END
  END Consume;

  PROCEDURE WriteLiterals(VAR dest: FlatFiles.File);
    VAR i: INTEGER;
  BEGIN
    IF litSize > 0 THEN
      Put(dest, litSize-1);
      FOR i := 0 TO litSize-1 DO Put(dest, literals[i]) END;
      litSize := 0
    END
  END WriteLiterals;

  PROCEDURE Compress*(VAR z, f: FlatFiles.File);
    VAR i, size, n, distance: INTEGER;
  BEGIN
    IF active THEN res := Busy
    ELSE
      IF Begin(z, f) THEN
        FOR i := 0 TO LEN(last)-1 DO last[i] := -1 END;
        size := f.size-f.pos; Header(z, "LZ77", TRUE, size); Fill(f); distance := 0;
        WHILE (status = OK) & (ready > 0) DO
          n := Match(distance);
          IF n >= MinMatch THEN
            WriteLiterals(z); Put(z, 128+n-3); WriteWord(z, distance)
          ELSE
            literals[litSize] := look[head]; INC(litSize); n := 1;
            IF litSize = LEN(literals) THEN WriteLiterals(z) END
          END;
          Consume(n); Fill(f)
        END;
        WriteLiterals(z); WriteWord(z, sum); WriteWord(z, check);
        Finish(z, f)
      END;
      res := status
    END
  END Compress;

  PROCEDURE Decode(VAR dest, source: FlatFiles.File; size: INTEGER);
    VAR tag, n, distance, b, a, c: INTEGER;
  BEGIN
    IF size > FlatFiles.MaxFileSize-dest.pos THEN status := TooLarge END;
    WHILE (status = OK) & (total < size) DO
      tag := Required(source); n := tag+1; distance := 0;
      IF (status = OK) & (tag >= 128) THEN
        n := tag-128+3; distance := ReadWord(source);
        IF (status = OK) & ((distance < 1) OR (distance > Window) OR
            (distance > total)) THEN status := Corrupt END
      END;
      IF (status = OK) & (n > size-total) THEN status := Corrupt END;
      WHILE (status = OK) & (n > 0) DO
        IF distance = 0 THEN b := Required(source)
        ELSE b := history[(total-distance) MOD Window]
        END;
        IF status = OK THEN Put(dest, b); Remember(b); DEC(n) END
      END
    END;
    IF status = OK THEN
      a := ReadWord(source); c := ReadWord(source);
      IF (status = OK) & ((a # sum) OR (c # check)) THEN status := Corrupt END
    END
  END Decode;

  PROCEDURE Decompress*(VAR f, z: FlatFiles.File);
    VAR size: INTEGER;
  BEGIN
    IF active THEN res := Busy
    ELSE
      IF Begin(f, z) THEN
        size := 0; Header(z, "LZ77", FALSE, size);
        IF status = OK THEN Decode(f, z, size) END;
        Finish(f, z)
      END;
      res := status
    END
  END Decompress;

BEGIN active := FALSE; res := OK
END LZ77.
