MODULE SSHPasswd;
  IMPORT FlatDir, D := FlatDrive;
  VAR block: ARRAY 128 OF BYTE;

  PROCEDURE Match*(user, password: ARRAY OF CHAR): BOOLEAN;
    VAR f: FlatDir.File;
      i, n, u, p, at, b: INTEGER;
      colon, same, found, ok, cr: BOOLEAN;
  BEGIN
    FlatDir.OpenExact(f, "ssh.users"); found := FALSE;
    IF f.open THEN
      u := 0; WHILE (u < LEN(user)) & (user[u] # 0X) DO INC(u) END;
      p := 0; WHILE (p < LEN(password)) & (password[p] # 0X) DO INC(p) END;
      at := 0; colon := FALSE; same := TRUE; ok := TRUE; cr := FALSE;
      WHILE (f.pos < f.size) & ok DO
        n := FlatDir.Read(f, block, LEN(block));
        ok := (n > 0) & ((D.res = D.OK) OR (D.res = D.EndOfFile));
        i := 0;
        WHILE (i < n) & ok DO
          b := block[i]; block[i] := 0; INC(i);
          IF b = 10 THEN
            found := found OR (colon & same & (at = p));
            at := 0; colon := FALSE; same := TRUE; cr := FALSE
          ELSIF cr THEN ok := FALSE
          ELSIF b = 13 THEN cr := TRUE
          ELSIF (b < 32) OR (b = 127) THEN ok := FALSE
          ELSIF (b = 58) & ~colon THEN
            same := same & (at = u); at := 0; colon := TRUE
          ELSE
            IF colon THEN
              IF (at >= p) OR (ORD(password[at]) # b) THEN same := FALSE END
            ELSE
              IF (at >= u) OR (ORD(user[at]) # b) THEN same := FALSE END
            END;
            INC(at)
          END
        END
      END;
      found := ok & (u > 0) & (p > 0) & (found OR (colon & same & (at = p)));
      FOR i := 0 TO LEN(block)-1 DO block[i] := 0 END;
      FlatDir.Close(f)
    END
    RETURN found
  END Match;
END SSHPasswd.
