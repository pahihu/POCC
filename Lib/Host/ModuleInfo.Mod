MODULE ModuleInfo;
  (*ORPC /b emits the static tables and implements the external bindings.*)
  TYPE
    Module* = POINTER TO ModDesc;
    Command* = PROCEDURE;
    ModuleName* = ARRAY 32 OF CHAR;
    ModDesc* = RECORD
      name*: ModuleName;
      next*: Module;
      cmd*, ent*: INTEGER
    END;
  VAR root*: Module;

  PROCEDURE StaticRoot ["comstime_module_root"](): Module;
  PROCEDURE StaticCommand ["comstime_module_command"](number: INTEGER; VAR name: ModuleName): Command;

  PROCEDURE Publish*(m: Module);
  BEGIN root := m
  END Publish;

  PROCEDURE Find*(name: ARRAY OF CHAR): Module;
    VAR m: Module;
  BEGIN m := root;
    WHILE (m # NIL) & (m.name # name) DO m := m.next END
    RETURN m
  END Find;

  PROCEDURE NextCommand*(m: Module; VAR pos: INTEGER; VAR name: ModuleName): Command;
    VAR command: Command;
  BEGIN
    name[0] := 0X; command := NIL;
    IF (pos >= m.cmd) & (pos < m.ent) THEN
      command := StaticCommand(pos, name); INC(pos)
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

BEGIN root := StaticRoot()
END ModuleInfo.
