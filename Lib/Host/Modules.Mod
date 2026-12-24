MODULE Modules;
  IMPORT MI := ModuleInfo;

  CONST
    OK* = 0; BadName* = 1; NoFile* = 2; BadVersion* = 4;
    BadObject* = 5; Busy* = 8; Disabled* = 9;

  TYPE
    Module* = MI.Module;
    Command* = MI.Command;
    ModuleName* = MI.ModuleName;
    ModDesc* = MI.ModDesc;

  VAR res*: INTEGER; loading: BOOLEAN;

  PROCEDURE Open ["pocc_host_module_open"](name: ARRAY OF CHAR;
      VAR context, count: INTEGER): INTEGER;
  PROCEDURE Initialize ["pocc_host_module_init"](context: INTEGER);
  PROCEDURE ReadCommand ["pocc_host_module_command"](context, number: INTEGER;
      VAR name: ModuleName): Command;

  PROCEDURE Find*(name: ARRAY OF CHAR): Module;
  BEGIN RETURN MI.Find(name)
  END Find;

  PROCEDURE NextCommand*(m: Module; VAR pos: INTEGER; VAR name: ModuleName): Command;
  BEGIN RETURN MI.NextCommand(m, pos, name)
  END NextCommand;

  PROCEDURE FindCommand*(m: Module; name: ModuleName): Command;
  BEGIN RETURN MI.FindCommand(m, name)
  END FindCommand;

  PROCEDURE Load*(name: ARRAY OF CHAR; VAR m: Module);
    VAR context, count: INTEGER;
  BEGIN
    m := MI.Find(name); res := OK;
    IF m = NIL THEN
      IF loading THEN res := Busy
      ELSE
        loading := TRUE;
        res := Open(name, context, count);
        IF res = OK THEN
          Initialize(context);
          m := MI.Register(name, count, context, ReadCommand);
          res := OK
        END;
        loading := FALSE
      END
    END
  END Load;

END Modules.
