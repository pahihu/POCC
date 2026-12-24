MODULE ModuleInfo;
  IMPORT SYSTEM;

  TYPE
    Module* = POINTER TO ModDesc;
    Command* = PROCEDURE;
    ModuleName* = ARRAY 32 OF CHAR;

    ModDesc* = RECORD
      name*: ModuleName;
      next*: Module;
      key*, num*, size*, refcnt*: INTEGER;
      data*, code*, imp*, cmd*, ent*, ptr*, unused*: INTEGER (*addresses*)
    END;

  VAR root*: Module;

  PROCEDURE Publish*(m: Module);
  BEGIN root := m
  END Publish;

  PROCEDURE Find*(name: ARRAY OF CHAR): Module;
    VAR m: Module;
  BEGIN
    m := root;
    WHILE (m # NIL) & (m.name # name) DO m := m.next END
    RETURN m
  END Find;

  PROCEDURE NextCommand*(m: Module; VAR pos: INTEGER;
                        VAR name: ModuleName): Command;
    VAR ch: CHAR; n, offset: INTEGER; command: Command;
  BEGIN
    command := NIL; n := 0; ch := 0X;
    IF pos < m.ent THEN SYSTEM.GET(pos, ch) END;
    WHILE (ch # 0X) & (n < LEN(name)-1) & (pos + 1 < m.ent) DO
      name[n] := ch; INC(n); INC(pos); SYSTEM.GET(pos, ch)
    END;
    name[n] := 0X;
    IF (n > 0) & (ch = 0X) THEN
      (*Round past the name terminator to the aligned code offset.*)
      pos := (pos + 4) DIV 4 * 4;
      IF pos + 4 <= m.ent THEN
        SYSTEM.GET(pos, offset); INC(pos, 4);
        command := SYSTEM.VAL(Command, m.code + offset)
      END
    END
    RETURN command
  END NextCommand;

  PROCEDURE FindCommand*(m: Module; wanted: ModuleName): Command;
    VAR pos: INTEGER; name: ModuleName; command: Command;
  BEGIN
    command := NIL;
    IF m # NIL THEN
      pos := m.cmd; command := NextCommand(m, pos, name);
      WHILE (command # NIL) & (name # wanted) DO
        command := NextCommand(m, pos, name)
      END
    END
    RETURN command
  END FindCommand;

BEGIN
  ASSERT(SYSTEM.SIZE(ModDesc) = 80);
  SYSTEM.GET(20, root)
END ModuleInfo.
