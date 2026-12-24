MODULE HTTPServeFiles;
  IMPORT HTTP, O := COberon, D := FlatDrive, Dir := FlatDir, FilePrefix;

  TYPE Filter* = PROCEDURE(name: ARRAY OF CHAR): BOOLEAN;
  VAR filePrefix*: FilePrefix.Name;
    fileFilter: Filter;
    file: Dir.File;

  PROCEDURE SetFilePrefix*(prefix: FilePrefix.Name);
  BEGIN
    filePrefix := prefix; filePrefix[LEN(filePrefix) - 1] := 0X
  END SetFilePrefix;

  PROCEDURE FileName(VAR name: Dir.Name): BOOLEAN;
    VAR i, j: INTEGER;
  BEGIN
    i := 0; j := 1;
    WHILE filePrefix[i] # 0X DO name[i] := filePrefix[i]; INC(i) END;
    IF i > 0 THEN name[i] := "."; INC(i) END;
    WHILE (i < Dir.MaxName) & (HTTP.request.path[j] # 0X) & (HTTP.request.path[j] # "/") DO
      name[i] := HTTP.request.path[j]; INC(i); INC(j)
    END;
    name[i] := 0X
    RETURN (j > 1) & (HTTP.request.path[j] = 0X)
  END FileName;

  PROCEDURE ReadChunk(VAR buffer: ARRAY OF BYTE; VAR n: INTEGER): INTEGER;
    VAR i, status: INTEGER;
  BEGIN
    n := file.size - file.pos;
    IF n > LEN(buffer) THEN n := LEN(buffer) END;
    status := 503;
    IF (Dir.Read(file, buffer, n) = n) & (D.res = D.OK) THEN
      i := 0;
      WHILE (i < n) & (buffer[i] < 128) DO INC(i) END;
      IF i = n THEN status := 200 ELSE status := 415 END
    END
    RETURN status
  END ReadChunk;

  PROCEDURE Serve(VAR buffer: ARRAY OF BYTE);
    VAR name: Dir.Name; i, dot, status, n: INTEGER; writing: BOOLEAN;
  BEGIN
    IF file.open THEN Dir.Close(file) END;
    IF file.open THEN HTTP.Error(503)
    ELSIF ~FileName(name) OR ((fileFilter # NIL) & ~fileFilter(name)) THEN HTTP.Error(404)
    ELSE
      Dir.OpenExact(file, name);
      IF D.res = D.NotFound THEN HTTP.Error(404)
      ELSIF D.res # D.OK THEN HTTP.Error(503)
      ELSE
        (*Validate the encoding before committing a success header.*)
        status := 200;
        WHILE (file.pos < file.size) & (status = 200) DO
          status := ReadChunk(buffer, n);
          O.Pause
        END;
        IF status = 200 THEN
          Dir.Seek(file, 0);
          IF D.res # D.OK THEN status := 503 END
        END;
        IF status = 200 THEN
          i := 0; dot := 0;
          WHILE name[i] # 0X DO
            IF name[i] = "." THEN dot := i END;
            INC(i)
          END;
          IF (i-dot = 5) & (name[dot+1] = "h") & (name[dot+2] = "t") &
              (name[dot+3] = "m") & (name[dot+4] = "l") THEN
            writing := HTTP.BeginResponse(file.size, "text/html")
          ELSE writing := HTTP.BeginResponse(file.size, "text/plain")
          END;
          IF ~HTTP.request.head THEN
            WHILE writing & (file.pos < file.size) DO
              writing := (ReadChunk(buffer, n) = 200) & HTTP.SendRaw(buffer, n)
            END
          END
        ELSE HTTP.Error(status)
        END;
        Dir.Close(file)
      END
    END
  END Serve;

  PROCEDURE Register*(filter: Filter);
  BEGIN
    fileFilter := filter; HTTP.SetFiles(Serve)
  END Register;

BEGIN
  filePrefix := "pub"; fileFilter := NIL; Dir.Init(file)
END HTTPServeFiles.
