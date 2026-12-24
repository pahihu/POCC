MODULE FlatDir;
  IMPORT D := FlatDrive, FilePrefix, WatchDog;
  CONST NameSize* = 20; MaxName* = NameSize - 1; MaxFileSize* = 7FFFFFFFH;
  TYPE
    Name* = ARRAY NameSize OF CHAR;
    Checkpoint* = PROCEDURE;
    File* = RECORD
      name*: Name;
      size*, modified*, head*, pos*, sector*, slot*: INTEGER;
      open*: BOOLEAN;
      native: INTEGER
    END;

  PROCEDURE Probe ["flat_probe"](name: ARRAY OF CHAR): INTEGER;
  PROCEDURE NativeOpen ["flat_open"](name: ARRAY OF CHAR; mode: INTEGER;
      VAR handle, size, modified: INTEGER): INTEGER;
  PROCEDURE NativeRead ["flat_read"](handle, pos: INTEGER; VAR data: ARRAY OF BYTE; count: INTEGER): INTEGER;
  PROCEDURE NativeWrite ["flat_write"](handle, pos: INTEGER; data: ARRAY OF BYTE; count: INTEGER): INTEGER;
  PROCEDURE NativeClose ["flat_close"](handle: INTEGER): INTEGER;
  PROCEDURE NativeDelete ["flat_delete"](name: ARRAY OF CHAR): INTEGER;
  PROCEDURE NativePublish ["flat_publish"](handle: INTEGER; name: ARRAY OF CHAR): INTEGER;
  PROCEDURE NativeTruncate ["flat_truncate"](handle: INTEGER): INTEGER;
  PROCEDURE NativeSame ["flat_same"](a, b: INTEGER): BOOLEAN;

  PROCEDURE NativeNameOK ["flat_name_ok"](name: ARRAY OF CHAR): BOOLEAN;

  PROCEDURE NameOK*(name: ARRAY OF CHAR): BOOLEAN;
  BEGIN RETURN NativeNameOK(name)
  END NameOK;

  PROCEDURE CopyName(name: ARRAY OF CHAR; VAR target: Name);
    VAR i: INTEGER;
  BEGIN i := 0; WHILE (i < MaxName) & (i < LEN(name)) & (name[i] # 0X) DO
      target[i] := name[i]; INC(i)
    END;
    target[i] := 0X
  END CopyName;

  PROCEDURE Init*(VAR f: File);
  BEGIN CLEAR(f); f.sector := -1; f.slot := -1
  END Init;

  PROCEDURE FindExact*(name: ARRAY OF CHAR; VAR sector, slot: INTEGER): BOOLEAN;
  BEGIN sector := 0; slot := 0;
    IF ~D.mounted THEN D.SetResult(D.NotMounted)
    ELSIF ~NameOK(name) THEN D.SetResult(D.BadName)
    ELSE D.SetResult(Probe(name)) END
    RETURN D.res = D.OK
  END FindExact;

  PROCEDURE Load(VAR f: File; name: ARRAY OF CHAR; mode: INTEGER);
  BEGIN
    D.SetResult(NativeOpen(name, mode, f.native, f.size, f.modified));
    IF D.res = D.OK THEN
      CopyName(name, f.name); f.open := TRUE; D.Retain;
      IF mode # 2 THEN f.sector := 0 END
    END
  END Load;

  PROCEDURE Create*(VAR f: File; name: ARRAY OF CHAR);
  BEGIN
    IF ~D.mounted THEN D.SetResult(D.NotMounted)
    ELSIF f.open THEN D.SetResult(D.Busy)
    ELSIF ~NameOK(name) THEN D.SetResult(D.BadName)
    ELSE Init(f); Load(f, name, 1)
    END
  END Create;

  PROCEDURE OpenStaged*(VAR f: File; name: Name);
  BEGIN Init(f);
    IF D.mounted THEN Load(f, name, 2) ELSE D.SetResult(D.NotMounted) END
  END OpenStaged;

  PROCEDURE OpenExact*(VAR f: File; name: ARRAY OF CHAR);
  BEGIN Init(f);
    IF ~D.mounted THEN D.SetResult(D.NotMounted)
    ELSIF ~NameOK(name) THEN D.SetResult(D.BadName)
    ELSE Load(f, name, 0)
    END
  END OpenExact;

  PROCEDURE Open*(VAR f: File; name: ARRAY OF CHAR);
    VAR pre: FilePrefix.Name; full: Name; i, j: INTEGER; fallback: BOOLEAN;
  BEGIN
    pre[0] := 0X; fallback := TRUE;
    IF D.mounted & NameOK(name) & (FilePrefix.source # NIL) THEN
      FilePrefix.source(pre);
      IF pre[0] # 0X THEN
        j := 0; WHILE (j < LEN(pre) - 1) & (pre[j] # 0X) DO full[j] := pre[j]; INC(j) END;
        full[j] := "."; INC(j); i := 0;
        WHILE (j < MaxName) & (name[i] # 0X) DO full[j] := name[i]; INC(i); INC(j) END;
        IF name[i] = 0X THEN
          full[j] := 0X; OpenExact(f, full);
          fallback := D.res = D.NotFound
        END
      END
    END;
    IF fallback THEN OpenExact(f, name) END
  END Open;

  PROCEDURE Valid*(VAR f: File): BOOLEAN;
  BEGIN
    IF ~D.mounted THEN D.SetResult(D.NotMounted)
    ELSIF ~f.open THEN D.SetResult(D.Closed)
    ELSE D.SetResult(D.OK) END
    RETURN D.res = D.OK
  END Valid;

  PROCEDURE CloseReader*(VAR f: File);
    VAR status, closed: INTEGER;
  BEGIN
    status := D.res;
    IF f.open THEN
      closed := NativeClose(f.native); f.open := FALSE; f.native := 0; D.Release;
      IF status = D.OK THEN status := closed END
    END;
    D.SetResult(status)
  END CloseReader;

  PROCEDURE Close*(VAR f: File);
  BEGIN IF Valid(f) THEN D.Sync; IF D.res = D.OK THEN CloseReader(f) END END
  END Close;

  PROCEDURE Seek*(VAR f: File; position: INTEGER);
  BEGIN IF Valid(f) THEN
      IF (position < 0) OR (position > f.size) THEN D.SetResult(D.BadArgument)
      ELSE f.pos := position END
    END
  END Seek;

  PROCEDURE ReadAt*(VAR f: File; position: INTEGER; VAR data: ARRAY OF BYTE; count: INTEGER): INTEGER;
    VAR n, done: INTEGER;
  BEGIN done := 0;
    IF Valid(f) THEN
      IF (position < 0) OR (position > f.size) OR (count < 0) OR (count > LEN(data)) THEN
        D.SetResult(D.BadArgument)
      ELSE n := f.size - position; IF count < n THEN n := count END;
        IF n > 0 THEN done := NativeRead(f.native, position, data, n) END;
        IF done < 0 THEN D.SetResult(-done); done := 0
        ELSIF done < count THEN D.SetResult(D.EndOfFile) END
      END
    END
    RETURN done
  END ReadAt;

  PROCEDURE Read*(VAR f: File; VAR data: ARRAY OF BYTE; count: INTEGER): INTEGER;
    VAR done: INTEGER;
  BEGIN done := ReadAt(f, f.pos, data, count); INC(f.pos, done)
    RETURN done
  END Read;

  PROCEDURE Write*(VAR f: File; data: ARRAY OF BYTE; count: INTEGER): INTEGER;
    VAR n, done: INTEGER;
  BEGIN done := 0;
    IF Valid(f) THEN
      IF (count < 0) OR (count > LEN(data)) THEN D.SetResult(D.BadArgument)
      ELSE
        n := MaxFileSize - f.pos; IF count < n THEN n := count END;
        IF n > 0 THEN done := NativeWrite(f.native, f.pos, data, n) END;
        IF done < 0 THEN D.SetResult(-done); done := 0
        ELSE
          INC(f.pos, done); IF f.pos > f.size THEN f.size := f.pos END;
          IF done > 0 THEN f.modified := WatchDog.Seconds END;
          IF done < n THEN D.SetResult(D.NoSpace)
          ELSIF done < count THEN D.SetResult(D.TooLarge) END
        END
      END
    END
    RETURN done
  END Write;

  PROCEDURE SameFile*(VAR a, b: File): BOOLEAN;
  BEGIN RETURN a.open & b.open & NativeSame(a.native, b.native)
  END SameFile;

  PROCEDURE Truncate*(VAR f: File);
  BEGIN IF Valid(f) THEN
      D.SetResult(NativeTruncate(f.native));
      IF D.res = D.OK THEN f.size := 0; f.pos := 0; f.modified := WatchDog.Seconds; D.Sync END
    END
  END Truncate;

  PROCEDURE Publish*(VAR f: File; name: Name): BOOLEAN;
    VAR published: BOOLEAN;
  BEGIN published := FALSE;
    IF Valid(f) THEN
      IF NameOK(name) THEN
        D.Sync;
        IF D.res = D.OK THEN
          D.SetResult(NativePublish(f.native, name)); published := D.res = D.OK;
          IF published THEN f.name := name; f.sector := 0 END
        END
      ELSE D.SetResult(D.BadName) END
    END
    RETURN published
  END Publish;

  PROCEDURE DeleteExact*(name: ARRAY OF CHAR; checkpoint: Checkpoint);
  BEGIN
    IF ~D.mounted THEN D.SetResult(D.NotMounted)
    ELSIF ~NameOK(name) THEN D.SetResult(D.BadName)
    ELSE D.SetResult(NativeDelete(name)) END
  END DeleteExact;

  PROCEDURE Delete*(name: ARRAY OF CHAR);
    VAR f: File;
  BEGIN Open(f, name);
    IF D.res = D.OK THEN
      CloseReader(f); IF D.res = D.OK THEN DeleteExact(f.name, NIL) END
    END
  END Delete;
END FlatDir.
