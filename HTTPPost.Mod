MODULE HTTPPost;
  IMPORT HTTP, O := COberon, D := FlatDrive, Dir := FlatDir;

  CONST DefaultBodyLimit* = 12 * 1024; CR = 0DX; LF = 0AX;
  VAR bodyLimit*, contentLength*: INTEGER;
    bodyFile*: Dir.Name;
    postFile: Dir.File;
    tempName: Dir.Name;
    bodySerial: INTEGER;

  PROCEDURE SetBodyLimit*(limit: INTEGER);
  BEGIN
    IF limit >= 0 THEN bodyLimit := limit END
  END SetBodyLimit;

  PROCEDURE* White(ch: CHAR): BOOLEAN;
  BEGIN RETURN (ch = " ") OR (ch = 09X)
  END White;

  PROCEDURE ReadContentLength(VAR ch: CHAR; VAR left: INTEGER; limit: INTEGER): INTEGER;
    VAR length, digit, quotient, remainder, status: INTEGER; digits: BOOLEAN;
  BEGIN
    WHILE White(ch) DO ch := HTTP.HeaderChar(left) END;
    digits := FALSE; length := 0; status := 200;
    quotient := limit DIV 10; remainder := limit MOD 10;
    WHILE (ch >= "0") & (ch <= "9") DO
      digits := TRUE; digit := ORD(ch) - ORD("0");
      IF status = 200 THEN
        IF (length > quotient) OR ((length = quotient) & (digit > remainder)) THEN
          status := 413
        ELSE length := length * 10 + digit
        END
      END;
      ch := HTTP.HeaderChar(left)
    END;
    WHILE White(ch) DO ch := HTTP.HeaderChar(left) END;
    IF ~digits OR (ch # CR) THEN status := 400 END;
    IF status = 200 THEN contentLength := length END
    RETURN status
  END ReadContentLength;

  PROCEDURE ReadHeaders(): INTEGER;
    VAR left, n, status, sizeStatus, limit: INTEGER; ch: CHAR;
      name: ARRAY 18 OF CHAR; seen: BOOLEAN;
  BEGIN
    left := HTTP.MaxHeaders; contentLength := 0; seen := FALSE; status := 200; sizeStatus := 200;
    limit := bodyLimit; ch := HTTP.HeaderChar(left);
    WHILE (ch # CR) & (status = 200) DO
      n := 0;
      WHILE (ch > " ") & (ch < 7FX) & (ch # ":") DO
        IF n < LEN(name) THEN
          IF (ch >= "A") & (ch <= "Z") THEN ch := CHR(ORD(ch) + 32) END;
          name[n] := ch; INC(n)
        END;
        ch := HTTP.HeaderChar(left)
      END;
      IF (ch # ":") OR (n = 0) THEN status := 400
      ELSE
        ch := HTTP.HeaderChar(left);
        IF n < LEN(name) THEN name[n] := 0X ELSE name[0] := 0X END;
        IF name = "content-length" THEN
          IF seen THEN status := 400
          ELSE
            seen := TRUE; sizeStatus := ReadContentLength(ch, left, limit);
            IF sizeStatus = 400 THEN status := 400 END
          END
        ELSIF name = "transfer-encoding" THEN status := 400
        END
      END;
      IF status = 200 THEN
        IF HTTP.EndHeaderLine(ch, left) THEN ch := HTTP.HeaderChar(left) ELSE status := 400 END
      END
    END;
    IF status = 200 THEN
      IF HTTP.HeaderChar(left) # LF THEN status := 400
      ELSIF ~seen THEN status := 411
      ELSE status := sizeStatus
      END
    END
    RETURN status
  END ReadHeaders;

  PROCEDURE DisposeBody;
  BEGIN
    IF postFile.open THEN Dir.Close(postFile) END;
    IF ~postFile.open & (tempName[0] # 0X) THEN
      Dir.DeleteExact(tempName, O.Pause);
      IF (D.res = D.OK) OR (D.res = D.NotFound) THEN
        tempName[0] := 0X;
        D.Sync
      END
    END
  END DisposeBody;

  PROCEDURE CreateBody(): BOOLEAN;
    VAR candidate: Dir.Name; i, digit, serial, first: INTEGER; created: BOOLEAN;
  BEGIN
    DisposeBody; created := FALSE; first := bodySerial;
    IF ~postFile.open & (tempName[0] = 0X) THEN
      REPEAT
        candidate := "httpbody.00000000"; serial := bodySerial;
        FOR i := 16 TO 9 BY -1 DO
          digit := serial MOD 16; serial := serial DIV 16;
          IF digit < 10 THEN candidate[i] := CHR(ORD("0") + digit)
          ELSE candidate[i] := CHR(ORD("a") + digit - 10)
          END
        END;
        IF bodySerial = 7FFFFFFFH THEN bodySerial := 0 ELSE INC(bodySerial) END;
        Dir.Create(postFile, candidate)
      UNTIL (D.res # D.Exists) OR (bodySerial = first);
      created := D.res = D.OK;
      IF created THEN tempName := candidate END
    END
    RETURN created
  END CreateBody;

  PROCEDURE SaveBody(VAR buffer: ARRAY OF BYTE): INTEGER;
    VAR remaining, n, i, status: INTEGER;
  BEGIN
    status := 503;
    IF CreateBody() THEN
      status := 200; remaining := contentLength;
      HTTP.SetReadTimeout(HTTP.Timeout);
      WHILE (remaining > 0) & (status = 200) DO
        n := remaining;
        IF n > LEN(buffer) THEN n := LEN(buffer) END;
        IF HTTP.ReadBytes(buffer, n) # n THEN status := 400
        ELSE
          i := 0;
          WHILE (i < n) & (buffer[i] < 128) DO INC(i) END;
          IF i # n THEN status := 415
          ELSIF (Dir.Write(postFile, buffer, n) # n) OR (D.res # D.OK) THEN status := 503
          ELSE DEC(remaining, n); O.Pause
          END
        END
      END;
      IF status = 200 THEN
        Dir.Close(postFile);
        IF postFile.open THEN status := 503
        ELSE bodyFile := tempName
        END
      END
    END
    RETURN status
  END SaveBody;

  PROCEDURE Handle(handler: HTTP.Handler; VAR buffer: ARRAY OF BYTE);
    VAR status: INTEGER;
  BEGIN
    status := ReadHeaders();
    IF status = 200 THEN
      IF handler = NIL THEN status := 404 ELSE status := SaveBody(buffer) END
    END;
    IF status = 200 THEN HTTP.Invoke(handler) ELSE HTTP.Error(status) END;
    DisposeBody; bodyFile[0] := 0X; contentLength := 0
  END Handle;

  PROCEDURE Register*(limit: INTEGER);
  BEGIN SetBodyLimit(limit); HTTP.SetPost(Handle)
  END Register;

BEGIN
  bodyLimit := DefaultBodyLimit; bodySerial := 0;
  bodyFile[0] := 0X; tempName[0] := 0X; Dir.Init(postFile)
END HTTPPost.
