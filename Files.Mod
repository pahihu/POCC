MODULE Files;
  IMPORT D := FlatDrive, Dir := FlatDir, FlatFiles, WatchDog, DateTime, Storage, SYSTEM;

  TYPE
    File* = POINTER TO FileDesc;
    Rider* = RECORD
      eof*: BOOLEAN;
      res*: INTEGER; (*bytes not transferred*)
      file: File;
      pos: INTEGER
    END;
    FileDesc* = RECORD
      next: File;
      name: FlatFiles.Name;
      disk: FlatFiles.File;
      created: INTEGER;
      registered, valid: BOOLEAN
    END;

  VAR registered: File;

  PROCEDURE Find(name: ARRAY OF CHAR): File;
    VAR f: File;
  BEGIN f := registered;
    WHILE (f # NIL) & (f.name # name) DO f := f.next END
    RETURN f
  END Find;

  PROCEDURE Forget(f: File);
    VAR p: File;
  BEGIN
    IF f # NIL THEN
      IF registered = f THEN registered := f.next
      ELSE p := registered; WHILE p.next # f DO p := p.next END; p.next := f.next
      END;
      f.next := NIL; f.valid := FALSE
    END
  END Forget;

  PROCEDURE CopyName(name: ARRAY OF CHAR; VAR target: FlatFiles.Name);
    VAR i: INTEGER;
  BEGIN
    i := 0;
    WHILE (i < Dir.MaxName) & (i < LEN(name)) & (name[i] # 0X) DO
      target[i] := name[i]; INC(i)
    END;
    target[i] := 0X
  END CopyName;

  PROCEDURE Activate(f: File): BOOLEAN;
  BEGIN
    IF (f = NIL) OR ~f.valid THEN D.SetResult(D.Closed)
    ELSIF ~D.mounted THEN D.SetResult(D.NotMounted)
    ELSIF f.disk.open THEN D.SetResult(D.OK)
    ELSIF f.registered THEN Dir.OpenExact(f.disk, f.name)
    ELSE Dir.OpenStaged(f.disk, f.name); D.SetResult(D.OK)
    END
    RETURN D.res = D.OK
  END Activate;

  PROCEDURE Old*(name: ARRAY OF CHAR): File;
    VAR f: File; disk: FlatFiles.File;
  BEGIN f := NIL;
    IF Dir.NameOK(name) THEN
      f := Find(name);
      IF f # NIL THEN
        IF ~Activate(f) THEN f := NIL END
      ELSE
        Dir.OpenExact(disk, name);
        IF D.res = D.OK THEN
          NEW(f);
          IF f # NIL THEN
            f.name := disk.name; f.disk := disk;
            f.valid := TRUE; f.registered := TRUE; f.next := registered; registered := f
          ELSE Dir.CloseReader(disk); D.SetResult(D.NoSpace)
          END
        END
      END
    ELSE D.SetResult(D.BadName)
    END
    RETURN f
  END Old;

  PROCEDURE New*(name: ARRAY OF CHAR): File;
    VAR f: File;
  BEGIN f := NIL; D.SetResult(D.BadName);
    IF Dir.NameOK(name) OR ((LEN(name) > 0) & (name[0] = 0X)) THEN
      NEW(f);
      IF f # NIL THEN
        CopyName(name, f.name); f.valid := TRUE;
        f.created := WatchDog.Seconds; Dir.Init(f.disk); D.SetResult(D.OK)
      ELSE D.SetResult(D.NoSpace)
      END
    END
    RETURN f
  END New;

  PROCEDURE OpenReader*(VAR desc: FileDesc; name: ARRAY OF CHAR): File;
    (*Caller-owned descriptor for a short, read-only operation. CloseReader
      invalidates the file and its riders before the descriptor goes away.*)
    VAR f: File;
  BEGIN
    f := NIL; CLEAR(desc); Dir.OpenExact(desc.disk, name);
    IF D.res = D.OK THEN
      desc.valid := TRUE; desc.name := desc.disk.name;
      f := SYSTEM.VAL(File, SYSTEM.ADR(desc))
    END
    RETURN f
  END OpenReader;

  PROCEDURE CloseReader*(VAR desc: FileDesc);
  BEGIN
    IF desc.disk.open THEN Dir.CloseReader(desc.disk) END; desc.valid := FALSE
  END CloseReader;

  PROCEDURE Close*(f: File);
  BEGIN
    D.SetResult(D.OK);
    IF (f # NIL) & f.valid & f.disk.open THEN
      IF f.registered THEN Dir.Close(f.disk)
      ELSE D.Sync()
      END
    END
  END Close;

  PROCEDURE CloseKeepingError(f: File);
    VAR status: INTEGER;
  BEGIN status := D.res; Close(f);
    IF status # D.OK THEN D.SetResult(status) END
  END CloseKeepingError;

  PROCEDURE InstallName(VAR f: Dir.File; name: ARRAY OF CHAR): BOOLEAN;
    VAR sector, slot, retired: INTEGER; exact: FlatFiles.Name;
      found, installed: BOOLEAN;
  BEGIN
    installed := FALSE; retired := 0;
    found := Dir.FindExact(name, sector, slot);
    IF found THEN retired := Dir.EntryHead(sector, slot)
    ELSIF D.res = D.NotFound THEN
      D.SetResult(D.OK);
      IF f.sector >= 0 THEN sector := f.sector; slot := f.slot; found := TRUE
      ELSE found := Dir.EmptySlot(sector, slot)
      END
    END;
    IF found THEN D.Sync() END;
    IF found & (D.res = D.OK) THEN
      IF (sector = f.sector) & (slot = f.slot) THEN retired := 0 END;
      CopyName(name, exact); Dir.BindName(f, exact, sector, slot);
      D.Sync(); installed := TRUE;
      IF (retired # 0) & (D.res = D.OK) THEN
        Dir.FreeChain(retired, NIL);
        IF D.res = D.OK THEN D.Sync() END
      END
    END
    RETURN installed
  END InstallName;

  PROCEDURE Register*(f: File);
    VAR previous: File;
  BEGIN
    D.SetResult(D.OK);
    IF (f # NIL) & f.valid & (f.name[0] # 0X) THEN
      IF f.registered THEN Close(f)
      ELSIF Activate(f) THEN
        previous := Find(f.name); Close(previous);
        IF D.res = D.OK THEN
          IF InstallName(f.disk, f.name) THEN
            Forget(previous);
            f.registered := TRUE; f.next := registered; registered := f;
            CloseKeepingError(f)
          END
        END
      END
    END
  END Register;

  PROCEDURE Purge*(f: File);
    VAR retired: INTEGER;
  BEGIN
    IF (f # NIL) & f.valid & (f.registered OR f.disk.open) THEN
      IF Activate(f) THEN
        retired := f.disk.head;
        Dir.Update(f.disk, 0, WatchDog.Seconds, 0);
        IF D.res = D.OK THEN Dir.Seek(f.disk, 0) END;
        IF (D.res = D.OK) & (retired # 0) THEN
          IF f.disk.sector >= 0 THEN D.Sync() END;
          Dir.FreeChain(retired, NIL)
        END;
        IF D.res = D.OK THEN D.Sync() END;
        IF (D.res = D.OK) & ~f.registered THEN Dir.Close(f.disk) END
      END
    ELSE D.SetResult(D.OK)
    END
  END Purge;

  PROCEDURE DiscardStaged*(f: File);
    (*If Register published the file before an I/O error, leave it intact.*)
    VAR status: INTEGER;
  BEGIN
    IF (f # NIL) & f.valid & ~f.registered THEN
      status := D.res; Purge(f);
      IF f.disk.open THEN Dir.CloseReader(f.disk) END;
      f.valid := FALSE; D.SetResult(status)
    END
  END DiscardStaged;

  PROCEDURE Delete*(name: ARRAY OF CHAR; VAR res: INTEGER);
    VAR f: File;
  BEGIN
    IF Dir.NameOK(name) THEN
      f := Find(name); Close(f);
      IF D.res = D.OK THEN
        Dir.DeleteExact(name, NIL);
        IF D.res = D.OK THEN Forget(f); D.Sync() END
      END
    ELSE D.SetResult(D.BadName)
    END;
    res := D.res
  END Delete;

  PROCEDURE Rename*(old, new: ARRAY OF CHAR; VAR res: INTEGER);
    VAR f, previous: File; wasOpen: BOOLEAN;
  BEGIN
    IF Dir.NameOK(old) & Dir.NameOK(new) THEN
      f := Find(old); wasOpen := (f # NIL) & f.disk.open;
      f := Old(old);
      IF f # NIL THEN
        previous := Find(new);
        IF previous # f THEN
          Close(previous);
          IF D.res = D.OK THEN
            IF InstallName(f.disk, new) THEN
              Forget(previous); f.name := f.disk.name
            END
          END
        END;
        IF ~wasOpen THEN CloseKeepingError(f) END
      END
    ELSE D.SetResult(D.BadName)
    END;
    res := D.res
  END Rename;

  PROCEDURE Length*(f: File): INTEGER;
    VAR size: INTEGER;
  BEGIN size := 0;
    IF (f # NIL) & f.valid THEN size := f.disk.size END
    RETURN size
  END Length;

  PROCEDURE Pair(text: ARRAY OF CHAR; off: INTEGER): INTEGER;
  BEGIN RETURN (ORD(text[off]) - ORD("0")) * 10 + ORD(text[off + 1]) - ORD("0")
  END Pair;

  PROCEDURE Date*(f: File): INTEGER;
    VAR seconds, stamp, year: INTEGER; text: ARRAY DateTime.ISOSize OF CHAR;
  BEGIN stamp := 0;
    IF (f # NIL) & f.valid THEN
      IF f.disk.open OR f.registered THEN seconds := f.disk.modified
      ELSE seconds := f.created
      END;
      DateTime.Format(seconds, text);
      year := (100 * Pair(text, 0) + Pair(text, 2)) MOD 100;
      stamp := (((((year MOD 64 * 16 + Pair(text, 5)) * 32 + Pair(text, 8)) *
          32 + Pair(text, 11)) * 64 + Pair(text, 14)) * 64) + Pair(text, 17)
    END
    RETURN stamp
  END Date;

  PROCEDURE Set*(VAR r: Rider; f: File; pos: INTEGER);
  BEGIN r.file := f;
    r.pos := Length(f);
    IF pos < 0 THEN r.pos := 0 ELSIF pos < r.pos THEN r.pos := pos END;
    r.eof := FALSE; r.res := 0
  END Set;

  PROCEDURE Pos*(VAR r: Rider): INTEGER;
  BEGIN RETURN r.pos END Pos;

  PROCEDURE Base*(VAR r: Rider): File;
  BEGIN RETURN r.file END Base;

  PROCEDURE Place(VAR r: Rider): BOOLEAN;
  BEGIN
    IF Activate(r.file) THEN
      IF r.pos > r.file.disk.size THEN r.pos := r.file.disk.size END;
      IF r.pos # r.file.disk.pos THEN Dir.Seek(r.file.disk, r.pos) END
    END
    RETURN D.res = D.OK
  END Place;

  PROCEDURE ReadByte*(VAR r: Rider; VAR x: BYTE);
  BEGIN x := 0; r.res := 1; r.eof := FALSE;
    IF Place(r) THEN
      IF FlatFiles.ReadByte(r.file.disk, x) THEN INC(r.pos); r.res := 0
      ELSE r.eof := FlatFiles.res = D.EndOfFile
      END
    END
  END ReadByte;

  PROCEDURE ReadBytes*(VAR r: Rider; VAR x: ARRAY OF BYTE; n: INTEGER);
    VAR done, i: INTEGER;
  BEGIN r.res := n; r.eof := FALSE;
    IF (n >= 0) & (n <= LEN(x)) THEN
      done := 0;
      IF Place(r) THEN done := Dir.Read(r.file.disk, x, n); INC(r.pos, done) END;
      r.res := n - done; r.eof := D.res = D.EndOfFile;
      FOR i := done TO n - 1 DO x[i] := 0 END
    ELSE D.SetResult(D.BadArgument)
    END
  END ReadBytes;

  PROCEDURE Read*(VAR r: Rider; VAR ch: CHAR);
    VAR b: BYTE;
  BEGIN ReadByte(r, b); ch := CHR(b)
  END Read;

  PROCEDURE ReadInt*(VAR r: Rider; VAR x: INTEGER);
    VAR b: ARRAY 4 OF BYTE;
  BEGIN ReadBytes(r, b, 4); x := D.Get32(b, 0)
  END ReadInt;

  PROCEDURE ReadSet*(VAR r: Rider; VAR s: SET);
    VAR x: INTEGER;
  BEGIN ReadInt(r, x); s := SYSTEM.VAL(SET, x)
  END ReadSet;

  PROCEDURE ReadReal*(VAR r: Rider; VAR x: REAL);
    VAR bits: INTEGER;
  BEGIN ReadInt(r, bits); x := SYSTEM.VAL(REAL, bits)
  END ReadReal;

  PROCEDURE ReadString*(VAR r: Rider; VAR x: ARRAY OF CHAR);
    VAR i: INTEGER; ch: CHAR;
  BEGIN i := 0; Read(r, ch);
    WHILE (ch # 0X) & (r.res = 0) DO
      IF i < LEN(x) - 1 THEN x[i] := ch; INC(i) END;
      Read(r, ch)
    END;
    IF LEN(x) > 0 THEN x[i] := 0X END
  END ReadString;

  PROCEDURE ReadNum*(VAR r: Rider; VAR x: INTEGER);
    VAR n, y: INTEGER; b: BYTE;
  BEGIN n := 32; y := 0; ReadByte(r, b);
    WHILE (b >= 80H) & (n > 4) & (r.res = 0) DO
      y := ROR(y + b - 80H, 7); DEC(n, 7); ReadByte(r, b)
    END;
    x := 0;
    IF r.res = 0 THEN
      IF n = 4 THEN
        IF (b < 8) OR ((b >= 78H) & (b < 80H)) THEN x := ROR(y + b MOD 10H, 4)
        ELSE r.res := 1; D.SetResult(D.Corrupt)
        END
      ELSE x := ASR(ROR(y + b, 7), n - 7)
      END
    END
  END ReadNum;

  PROCEDURE WriteByte*(VAR r: Rider; x: BYTE);
  BEGIN r.res := 1; r.eof := FALSE;
    IF Place(r) THEN
      IF FlatFiles.WriteByte(r.file.disk, x) THEN INC(r.pos); r.res := 0 END
    END
  END WriteByte;

  PROCEDURE WriteBytes*(VAR r: Rider; x: ARRAY OF BYTE; n: INTEGER);
    VAR done: INTEGER;
  BEGIN r.res := n; r.eof := FALSE;
    IF (n >= 0) & (n <= LEN(x)) THEN
      IF Place(r) THEN done := Dir.Write(r.file.disk, x, n); INC(r.pos, done); DEC(r.res, done) END
    ELSE D.SetResult(D.BadArgument)
    END
  END WriteBytes;

  PROCEDURE Write*(VAR r: Rider; ch: CHAR);
  BEGIN WriteByte(r, ORD(ch)) END Write;

  PROCEDURE WriteInt*(VAR r: Rider; x: INTEGER);
    VAR old: INTEGER; ok: BOOLEAN;
  BEGIN r.res := 4; r.eof := FALSE;
    IF Place(r) THEN
      old := r.pos; ok := FlatFiles.WriteInt(r.file.disk, x);
      r.pos := r.file.disk.pos;
      IF ok THEN r.res := 0 ELSE DEC(r.res, r.pos - old) END
    END
  END WriteInt;

  PROCEDURE WriteSet*(VAR r: Rider; s: SET);
  BEGIN WriteInt(r, SYSTEM.VAL(INTEGER, s)) END WriteSet;

  PROCEDURE WriteReal*(VAR r: Rider; x: REAL);
  BEGIN WriteInt(r, SYSTEM.VAL(INTEGER, x)) END WriteReal;

  PROCEDURE WriteString*(VAR r: Rider; x: ARRAY OF CHAR);
    VAR i: INTEGER;
  BEGIN i := 0; r.res := 0;
    WHILE (i < LEN(x)) & (x[i] # 0X) & (r.res = 0) DO
      Write(r, x[i]); INC(i)
    END;
    IF r.res = 0 THEN WriteByte(r, 0) END
  END WriteString;

  PROCEDURE WriteNum*(VAR r: Rider; x: INTEGER);
  BEGIN r.res := 0;
    WHILE ((x < -40H) OR (x >= 40H)) & (r.res = 0) DO
      WriteByte(r, x MOD 80H + 80H); x := ASR(x, 7)
    END;
    IF r.res = 0 THEN WriteByte(r, x MOD 80H) END
  END WriteNum;

  PROCEDURE Init*;
  BEGIN
    IF ~D.mounted THEN D.Mount() END
  END Init;

  PROCEDURE RestoreList*;
    (*Compatibility hook for the Project Oberon collector. The registered list is a strong root.*)
  BEGIN
  END RestoreList;

BEGIN registered := NIL
END Files.
