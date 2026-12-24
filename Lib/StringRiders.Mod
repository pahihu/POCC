MODULE StringRiders;
  IMPORT Riders, SYSTEM;

  TYPE Rider* = RECORD (Riders.Rider)
    data: INTEGER
  END;

  PROCEDURE ByteAt(VAR base: Riders.Rider; pos: INTEGER): INTEGER;
    VAR ch: CHAR;
  BEGIN
    SYSTEM.GET(base(Rider).data + pos, ch)
    RETURN ORD(ch)
  END ByteAt;

  PROCEDURE Open*(VAR r: Rider; text: ARRAY OF CHAR);
    (*The caller keeps text alive and unchanged while using the rider.*)
    VAR len: INTEGER;
  BEGIN
    len := 0;
    WHILE (len < LEN(text)) & (text[len] # 0X) DO INC(len) END;
    r.data := SYSTEM.ADR(text); Riders.Init(r, len, ByteAt)
  END Open;
END StringRiders.
