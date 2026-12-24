MODULE Input;
  (*Device-independent character input; configure both callbacks before use.*)
  TYPE
    Reader* = PROCEDURE(): CHAR;
    Ready* = PROCEDURE(): BOOLEAN;
  VAR read: Reader;
    available: Ready;

  PROCEDURE Init*(get: Reader; ready: Ready);
  BEGIN ASSERT((get # NIL) & (ready # NIL));
    read := get; available := ready
  END Init;

  PROCEDURE Available*(): INTEGER;
    VAR count: INTEGER;
  BEGIN IF available() THEN count := 1 ELSE count := 0 END
    RETURN count
  END Available;

  PROCEDURE Read*(VAR ch: CHAR);
  BEGIN ch := read()
  END Read;
END Input.
