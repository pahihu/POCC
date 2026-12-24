MODULE SSHClientSCP;
  IMPORT SSH := SSHClient, D := FlatDrive, F := FlatDir;
  CONST
    RemotePathMax* = 120;
    TransferError* = 9; FileError* = 10;
    LF = 10; Block = 512;
  VAR
    busy: BOOLEAN;
    file: F.File;
    stream: SSH.Stream;
    buffer: ARRAY Block OF BYTE;
    base: ARRAY RemotePathMax+1 OF CHAR;

  PROCEDURE Printable(ch: CHAR): BOOLEAN;
  BEGIN RETURN (ch >= " ") & (ch # 7FX)
  END Printable;

  PROCEDURE Plain(ch: CHAR): BOOLEAN;
  BEGIN
    RETURN (ch >= "a") & (ch <= "z") OR (ch >= "A") & (ch <= "Z") OR
      (ch >= "0") & (ch <= "9") OR (ch = "_") OR (ch = "-") OR (ch = ".") OR (ch = "/")
  END Plain;

  PROCEDURE Command(path: ARRAY OF CHAR; upload: BOOLEAN; VAR command: ARRAY OF CHAR): BOOLEAN;
    VAR i, n, first, at: INTEGER; ch: CHAR; quote, good: BOOLEAN;
  BEGIN
    n := 0; first := 0; quote := FALSE; good := TRUE;
    WHILE (n < LEN(path)) & (n <= RemotePathMax) & (path[n] # 0X) DO
      ch := path[n]; good := good & Printable(ch); quote := quote OR ~Plain(ch);
      INC(n); IF ch = "/" THEN first := n END
    END;
    good := good & (n <= RemotePathMax) & (n < LEN(path)) & (n > 0) & (upload OR (first < n));
    IF good THEN
      FOR i := first TO n-1 DO base[i-first] := path[i] END;
      base[n-first] := 0X;
      IF ~upload THEN good := (base # ".") & (base # "..") END
    END;
    IF good THEN
      IF upload THEN command := "scp -t " ELSE command := "scp -f " END;
      at := 7;
      IF quote THEN command[at] := "'"; INC(at) END;
      IF path[0] = "-" THEN command[at] := "."; command[at+1] := "/"; INC(at, 2) END;
      FOR i := 0 TO n-1 DO
        ch := path[i];
        IF ch = "'" THEN
          command[at] := "'"; command[at+1] := "\"; command[at+2] := "'"; INC(at, 3)
        END;
        command[at] := ch; INC(at)
      END;
      IF quote THEN command[at] := "'"; INC(at) END;
      command[at] := 0X
    END
    RETURN good
  END Command;

  PROCEDURE LocalName(name: ARRAY OF CHAR): BOOLEAN;
    VAR i: INTEGER; good: BOOLEAN;
  BEGIN
    good := F.NameOK(name) & (name # ".") & (name # ".."); i := 0;
    IF good THEN
      WHILE (name[i] # 0X) & good DO good := Printable(name[i]); INC(i) END
    END
    RETURN good
  END LocalName;

  PROCEDURE SendOK(VAR io: SSH.Stream): BOOLEAN;
    VAR b: ARRAY 1 OF BYTE;
  BEGIN b[0] := 0
    RETURN SSH.Write(io, b, 1)
  END SendOK;

  PROCEDURE ReceiveOK(VAR io: SSH.Stream): BOOLEAN;
    VAR b: ARRAY 1 OF BYTE;
  BEGIN RETURN (SSH.Read(io, b, 1) = 1) & (b[0] = 0)
  END ReceiveOK;

  PROCEDURE SendHeader(VAR io: SSH.Stream): BOOLEAN;
    VAR prefix: ARRAY 7 OF CHAR; digits: ARRAY 10 OF BYTE; n, i, at: INTEGER;
  BEGIN
    n := file.size; i := 0;
    REPEAT digits[i] := n MOD 10 + 48; INC(i); n := n DIV 10 UNTIL n = 0;
    prefix := "C0644 ";
    FOR n := 0 TO 5 DO buffer[n] := ORD(prefix[n]) END; at := 6;
    REPEAT DEC(i); buffer[at] := digits[i]; INC(at) UNTIL i = 0;
    buffer[at] := 32; INC(at); i := 0;
    WHILE file.name[i] # 0X DO buffer[at] := ORD(file.name[i]); INC(at); INC(i) END;
    buffer[at] := LF
    RETURN SSH.Write(io, buffer, at+1)
  END SendHeader;

  PROCEDURE Upload(VAR io: SSH.Stream): INTEGER;
    VAR n, remaining, status: INTEGER;
  BEGIN
    status := SSH.OK; remaining := file.size;
    IF ~ReceiveOK(io) OR ~SendHeader(io) OR ~ReceiveOK(io) THEN status := TransferError END;
    WHILE (status = SSH.OK) & (remaining > 0) DO
      n := remaining; IF n > LEN(buffer) THEN n := LEN(buffer) END;
      IF (F.Read(file, buffer, n) # n) OR (D.res # D.OK) THEN status := FileError
      ELSIF ~SSH.Write(io, buffer, n) THEN status := TransferError
      ELSE DEC(remaining, n)
      END
    END;
    IF (status = SSH.OK) & (~SendOK(io) OR ~ReceiveOK(io)) THEN status := TransferError END
    RETURN status
  END Upload;

  PROCEDURE HeaderSize(n: INTEGER): INTEGER;
    VAR i, digit, size, nameAt: INTEGER; good: BOOLEAN;
  BEGIN
    good := (n >= 9) & (buffer[0] = 67) & (buffer[5] = 32); size := 0; i := 6;
    WHILE good & (i < n) & (buffer[i] # 32) DO
      digit := buffer[i]-48;
      good := (digit >= 0) & (digit <= 9) & (size <= (F.MaxFileSize-digit) DIV 10);
      IF good THEN size := size*10+digit END;
      INC(i)
    END;
    good := good & (i > 6) & (i+1 < n);
    nameAt := i+1;
    FOR i := 1 TO 4 DO good := good & (buffer[i] >= 48) & (buffer[i] <= 55) END;
    IF good THEN
      i := 0;
      WHILE good & (nameAt+i < n) DO
        good := (i < LEN(base)) & (base[i] # 0X) & (buffer[nameAt+i] = ORD(base[i]));
        INC(i)
      END;
      good := good & (i < LEN(base)) & (base[i] = 0X)
    END;
    IF ~good THEN size := -1 END
    RETURN size
  END HeaderSize;

  PROCEDURE ReceiveHeader(VAR io: SSH.Stream): INTEGER;
    VAR b: ARRAY 1 OF BYTE; n, size: INTEGER; good: BOOLEAN;
  BEGIN
    n := 0; size := -1;
    IF (SSH.Read(io, b, 1) = 1) & (b[0] = 67) THEN
      REPEAT
        buffer[n] := b[0]; INC(n); good := SSH.Read(io, b, 1) = 1
      UNTIL ~good OR (b[0] = LF) OR (n = LEN(buffer));
      IF good & (b[0] = LF) THEN size := HeaderSize(n) END
    END
    RETURN size
  END ReceiveHeader;

  PROCEDURE Download(VAR io: SSH.Stream): INTEGER;
    VAR n, remaining, status: INTEGER;
  BEGIN
    status := TransferError; remaining := 0;
    IF SendOK(io) THEN
      remaining := ReceiveHeader(io);
      IF (remaining >= 0) & SendOK(io) THEN status := SSH.OK END
    END;
    WHILE (status = SSH.OK) & (remaining > 0) DO
      n := remaining; IF n > LEN(buffer) THEN n := LEN(buffer) END;
      IF SSH.Read(io, buffer, n) # n THEN status := TransferError
      ELSIF (F.Write(file, buffer, n) # n) OR (D.res # D.OK) THEN status := FileError
      ELSE DEC(remaining, n)
      END
    END;
    IF (status = SSH.OK) & (~ReceiveOK(io) OR ~SendOK(io)) THEN status := TransferError END
    RETURN status
  END Download;

  PROCEDURE Copy*(login: SSH.Login; entropy: SSH.Random; verifier: SSH.Verify;
                  upload: BOOLEAN; local: F.Name; remote: ARRAY OF CHAR): INTEGER;
    VAR command: ARRAY 4*RemotePathMax+12 OF CHAR; transfer: SSH.Transfer;
      status: INTEGER;
  BEGIN
    IF busy THEN status := SSH.Busy
    ELSIF ~LocalName(local) OR ~Command(remote, upload, command) THEN status := SSH.Invalid
    ELSIF ~D.mounted THEN status := FileError
    ELSE
      busy := TRUE; F.Init(file);
      IF upload THEN F.OpenExact(file, local); transfer := Upload
      ELSE D.SetResult(D.OK); F.OpenStaged(file, local); transfer := Download
      END;
      status := FileError;
      IF file.open & (D.res = D.OK) THEN
        status := SSH.Exec(login, entropy, verifier, command, transfer, stream);
        IF ~upload THEN
          IF status = SSH.OK THEN
            IF ~F.Publish(file, local) OR (D.res # D.OK) THEN status := FileError END
          END;
          IF file.sector < 0 THEN D.SetResult(D.OK); F.Truncate(file) END
        END
      END;
      IF file.open THEN
        D.SetResult(D.OK); F.CloseReader(file);
        IF (status = SSH.OK) & (D.res # D.OK) THEN status := FileError END
      END;
      busy := FALSE
    END
    RETURN status
  END Copy;
BEGIN busy := FALSE
END SSHClientSCP.
