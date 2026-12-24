MODULE Riders;
  CONST eof* = -1; error* = -2;

  TYPE Rider* = RECORD
    pos*, length*: INTEGER;
    failed*: BOOLEAN;
    read: PROCEDURE (VAR r: Rider; pos: INTEGER): INTEGER
  END;
    ReadProc* = PROCEDURE (VAR r: Rider; pos: INTEGER): INTEGER;

  PROCEDURE* Set*(VAR r: Rider; pos: INTEGER);
  BEGIN
    ASSERT((pos >= 0) & (pos <= r.length));
    r.pos := pos; r.failed := r.read = NIL
  END Set;

  (*read returns a byte at pos, or error. At handles bounds and EOF. *)
  PROCEDURE Init*(VAR r: Rider; length: INTEGER; read: ReadProc);
  BEGIN
    ASSERT(length >= 0);
    r.length := length; r.read := read; Set(r, 0)
  END Init;

  (*Indexed reads leave pos unchanged. A read error persists until Set. *)
  PROCEDURE At*(VAR r: Rider; pos: INTEGER): INTEGER;
    VAR code: INTEGER;
  BEGIN
    code := eof;
    IF r.failed THEN code := error
    ELSIF (pos >= 0) & (pos < r.length) THEN
      code := r.read(r, pos); r.failed := code = error
    END
    RETURN code
  END At;

  PROCEDURE Read*(VAR r: Rider): INTEGER;
    VAR code: INTEGER;
  BEGIN
    code := At(r, r.pos);
    IF code >= 0 THEN INC(r.pos) END
    RETURN code
  END Read;
END Riders.
