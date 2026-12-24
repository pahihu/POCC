MODULE Shell;
  IMPORT Input, Out, Modules := ModuleInfo;

  TYPE Loader* = PROCEDURE(name: ARRAY OF CHAR);
    Parameters* = PROCEDURE(text: ARRAY OF CHAR; pos: INTEGER);

  (*One console owns these buffers. Keep them off the coroutine stack.*)
  VAR running: BOOLEAN; loader: Loader;
    line: ARRAY 80 OF CHAR;
    argument: INTEGER;
    first, second: Modules.ModuleName;

  PROCEDURE SetLoader*(proc: Loader);
  BEGIN loader := proc
  END SetLoader;

  PROCEDURE White(ch: CHAR): BOOLEAN;
  BEGIN RETURN (ch = " ") OR (ch = 09X)
  END White;

  PROCEDURE SkipSpace(line: ARRAY OF CHAR; VAR pos: INTEGER);
  BEGIN WHILE White(line[pos]) DO INC(pos) END
  END SkipSpace;

  PROCEDURE GetArgument*(VAR value: ARRAY OF CHAR): BOOLEAN;
    (*The remainder of the current command, with trailing whitespace removed.*)
    VAR end, i: INTEGER; ok: BOOLEAN;
  BEGIN
    end := argument;
    WHILE line[end] # 0X DO INC(end) END;
    WHILE (end > argument) & White(line[end-1]) DO DEC(end) END;
    ok := end - argument < LEN(value);
    IF ok THEN
      FOR i := 0 TO end - argument - 1 DO value[i] := line[argument + i] END;
      value[end - argument] := 0X
    END
    RETURN ok
  END GetArgument;

  PROCEDURE ReadName(line: ARRAY OF CHAR; VAR pos: INTEGER;
                     VAR name: Modules.ModuleName): BOOLEAN;
    VAR n: INTEGER; ch: CHAR;
  BEGIN
    n := 0; ch := line[pos];
    WHILE (ch # 0X) & (ch # ".") & ~White(ch) & (n < LEN(name)-1) DO
      name[n] := ch; INC(n); INC(pos); ch := line[pos]
    END;
    name[n] := 0X
    RETURN (n > 0) & ((ch = 0X) OR (ch = ".") OR White(ch))
  END ReadName;

  PROCEDURE ShowModules*;
    VAR m: Modules.Module;
  BEGIN
    m := Modules.root;
    WHILE m # NIL DO
      Out.String(m.name); Out.Ln;
      m := m.next
    END
  END ShowModules;

  PROCEDURE FindModule(name: Modules.ModuleName): Modules.Module;
    VAR m: Modules.Module;
  BEGIN
    m := Modules.Find(name);
    IF m = NIL THEN Out.String("Unknown module: "); Out.String(name); Out.Ln END
    RETURN m
  END FindModule;

  PROCEDURE ReadModuleArgument(VAR name: Modules.ModuleName): BOOLEAN;
    VAR pos: INTEGER; valid: BOOLEAN;
  BEGIN
    pos := argument; valid := ReadName(line, pos, name); SkipSpace(line, pos)
    RETURN valid & (line[pos] = 0X)
  END ReadModuleArgument;

  PROCEDURE ShowCommands*;
    VAR name: Modules.ModuleName; m: Modules.Module;
      pos: INTEGER; command: Modules.Command;
  BEGIN
    IF ReadModuleArgument(name) THEN
      m := FindModule(name);
      IF m # NIL THEN
        pos := m.cmd; command := Modules.NextCommand(m, pos, name);
        IF command = NIL THEN Out.String("No commands"); Out.Ln END;
        WHILE command # NIL DO
          Out.String(name); Out.Ln;
          command := Modules.NextCommand(m, pos, name)
        END
      END
    ELSE Out.String("Usage: ShowCommands <Module>"); Out.Ln
    END
  END ShowCommands;

  PROCEDURE Load*;
    VAR name: Modules.ModuleName;
  BEGIN
    IF loader = NIL THEN Out.String("No module loader installed"); Out.Ln
    ELSIF ReadModuleArgument(name) THEN loader(name)
    ELSE Out.String("Usage: Load <Module>"); Out.Ln
    END
  END Load;

  PROCEDURE Usage(parameters: Parameters);
  BEGIN
    Out.String("Use ");
    IF loader # NIL THEN Out.String("Load <Module>, ") END;
    Out.String("ShowCommands <Module>, or [Module.]Command");
    IF parameters # NIL THEN Out.String(" [arguments]") END;
    Out.Ln
  END Usage;

  PROCEDURE Invoke(m: Modules.Module; wanted: Modules.ModuleName;
                   parameters: Parameters; args: INTEGER);
    VAR command: Modules.Command;
  BEGIN
    command := Modules.FindCommand(m, wanted);
    IF (parameters = NIL) & (line[args] # 0X) &
      (command # ShowCommands) & (command # Load) THEN
      Usage(parameters)
    ELSIF command # NIL THEN
      IF parameters # NIL THEN parameters(line, args) END;
      argument := args; command; argument := LEN(line)-1
    ELSE Out.String("Unknown command: "); Out.String(m.name); Out.Char(".");
      Out.String(wanted); Out.Ln
    END
  END Invoke;

  PROCEDURE Execute(home: ARRAY OF CHAR; parameters: Parameters);
    VAR pos, args: INTEGER;
      m: Modules.Module; valid: BOOLEAN;
  BEGIN
    pos := 0; SkipSpace(line, pos);
    IF line[pos] # 0X THEN
      valid := ReadName(line, pos, first);
      IF valid THEN
        IF line[pos] = "." THEN
          INC(pos); valid := ReadName(line, pos, second)
        ELSE
          second := first; first := home
        END;
        args := pos;
        SkipSpace(line, args);
        valid := valid & ((line[args] = 0X) OR (args > pos));
        IF valid THEN
          m := FindModule(first);
          IF m # NIL THEN Invoke(m, second, parameters, args) END
        END
      END;
      IF ~valid THEN Usage(parameters) END
    END
  END Execute;

  PROCEDURE ExecuteLineAs*(text, home: ARRAY OF CHAR; parameters: Parameters);
    VAR n: INTEGER;
  BEGIN
    IF ~running THEN
      n := 0;
      WHILE (n < LEN(text)) & (n < LEN(line)-1) & (text[n] # 0X) DO
        line[n] := text[n]; INC(n)
      END;
      IF (n < LEN(text)) & (text[n] = 0X) THEN
        line[n] := 0X; running := TRUE; Execute(home, parameters); running := FALSE
      END
    END
  END ExecuteLineAs;

  PROCEDURE ExecuteLine*(text: ARRAY OF CHAR);
  BEGIN ExecuteLineAs(text, "Shell", NIL)
  END ExecuteLine;

  PROCEDURE RunSession(home: ARRAY OF CHAR; parameters: Parameters);
    VAR len: INTEGER; ch: CHAR;
      afterCR, overflow: BOOLEAN;
  BEGIN
    IF running THEN Out.String("Shell is already running"); Out.Ln
    ELSE
      running := TRUE; afterCR := FALSE;
      REPEAT
        Out.String("> "); len := 0; overflow := FALSE;
        REPEAT
          Input.Read(ch);
          IF afterCR & (ch = 0AX) THEN Input.Read(ch) END;
          afterCR := FALSE;
          IF (ch = 08X) OR (ch = 7FX) THEN
            IF ~overflow & (len > 0) THEN
              DEC(len); Out.Char(08X); Out.Char(" "); Out.Char(08X)
            END
          ELSIF White(ch) OR ((" " <= ch) & (ch <= "~")) THEN
            IF len = LEN(line)-1 THEN overflow := TRUE
            ELSE line[len] := ch; INC(len); Out.Char(ch)
            END
          END
        UNTIL (ch = 0DX) OR (ch = 0AX);
        afterCR := ch = 0DX; Out.Ln;
        IF overflow THEN Out.String("Line too long"); Out.Ln
        ELSE line[len] := 0X; Execute(home, parameters)
        END
      UNTIL FALSE
    END
  END RunSession;

  PROCEDURE RunAs*(home: ARRAY OF CHAR; parameters: Parameters);
  BEGIN RunSession(home, parameters)
  END RunAs;

  PROCEDURE IgnoreParameters(text: ARRAY OF CHAR; pos: INTEGER);
  END IgnoreParameters;

  PROCEDURE RunWithArguments*(home: ARRAY OF CHAR);
  BEGIN RunAs(home, IgnoreParameters)
  END RunWithArguments;

  PROCEDURE Run*;
  BEGIN RunAs("Shell", NIL)
  END Run;

BEGIN running := FALSE; loader := NIL; argument := LEN(line)-1; line[argument] := 0X
END Shell.
