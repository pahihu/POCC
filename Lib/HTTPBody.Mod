MODULE HTTPBody;
  IMPORT HTTP;
  CONST CR = 0DX; LF = 0AX;

  PROCEDURE* White(ch: CHAR): BOOLEAN;
  BEGIN RETURN (ch = " ") OR (ch = 09X)
  END White;

  PROCEDURE ReadContentLength*(VAR ch: CHAR; VAR left: INTEGER; limit: INTEGER; VAR contentLength: INTEGER): INTEGER;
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

  PROCEDURE XMLMedia(VAR ch: CHAR; VAR left: INTEGER): BOOLEAN;
    VAR name: ARRAY 17 OF CHAR; i: INTEGER;
  BEGIN
    WHILE White(ch) DO ch := HTTP.HeaderChar(left) END;
    i := 0;
    WHILE (ch > " ") & (ch < 7FX) & (ch # ";") & (i < LEN(name)-1) DO
      IF (ch >= "A") & (ch <= "Z") THEN ch := CHR(ORD(ch)+32) END;
      name[i] := ch; INC(i); ch := HTTP.HeaderChar(left)
    END;
    name[i] := 0X;
    WHILE White(ch) DO ch := HTTP.HeaderChar(left) END
    RETURN ((name = "text/xml") OR (name = "application/xml")) & ((ch = CR) OR (ch = ";"))
  END XMLMedia;

  PROCEDURE ReadHeaders*(limit: INTEGER; xml: BOOLEAN; VAR contentLength: INTEGER): INTEGER;
    VAR left, n, status, sizeStatus: INTEGER; ch: CHAR;
      name: ARRAY 18 OF CHAR; seen, media, mediaOK: BOOLEAN;
  BEGIN
    left := HTTP.MaxHeaders; contentLength := 0; seen := FALSE; status := 200; sizeStatus := 200;
    media := FALSE; mediaOK := FALSE; ch := HTTP.HeaderChar(left);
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
            seen := TRUE; sizeStatus := ReadContentLength(ch, left, limit, contentLength);
            IF sizeStatus = 400 THEN status := 400 END
          END
        ELSIF xml & (name = "content-type") THEN
          IF media THEN status := 400
          ELSE media := TRUE; mediaOK := XMLMedia(ch, left)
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
      ELSIF (sizeStatus = 200) & xml & ~mediaOK THEN status := 415
      ELSE status := sizeStatus
      END
    END
    RETURN status
  END ReadHeaders;

END HTTPBody.
