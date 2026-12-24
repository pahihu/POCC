MODULE ModuleInfo;
  (*ORPC emits the startup catalog and installs it before the application body.*)
  TYPE
    Module* = POINTER TO ModDesc;
    Command* = PROCEDURE;
    ModuleName* = ARRAY 32 OF CHAR;
    StaticLookup* = PROCEDURE(number: INTEGER; VAR name: ModuleName): Command;
    DynamicLookup* = PROCEDURE(context, number: INTEGER; VAR name: ModuleName): Command;
    ModDesc* = RECORD
      name*: ModuleName;
      next*: Module;
      cmd*, ent*: INTEGER;
      context: INTEGER;
      lookup: DynamicLookup
    END;
  VAR root*: Module; staticLookup: StaticLookup;

  PROCEDURE StaticRoot ["pocc_module_root"](): Module;
  PROCEDURE StaticCommand ["pocc_module_command"](number: INTEGER; VAR name: ModuleName): Command;

  PROCEDURE InstallCatalog*(m: Module; lookup: StaticLookup);
  BEGIN root := m; staticLookup := lookup
  END InstallCatalog;

  PROCEDURE Register*(name: ARRAY OF CHAR; count, context: INTEGER; lookup: DynamicLookup): Module;
    VAR m: Module;
  BEGIN
    NEW(m); m.name := name; m.cmd := 0; m.ent := count;
    m.context := context; m.lookup := lookup; m.next := root; root := m
    RETURN m
  END Register;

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
      IF m.lookup # NIL THEN command := m.lookup(m.context, pos, name)
      ELSIF staticLookup # NIL THEN command := staticLookup(pos, name)
      END;
      INC(pos)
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

END ModuleInfo.
