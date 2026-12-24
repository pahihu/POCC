MODULE Shell;
  IMPORT Input, Out, Modules, SYSTEM;

  (*One console owns these buffers. Keep them off the coroutine stack.*)
  VAR running: BOOLEAN;
    line: ARRAY 80 OF CHAR;
    first, second, commandName: Modules.ModuleName;

  PROCEDURE White(ch: CHAR): BOOLEAN;
  BEGIN RETURN (ch = " ") OR (ch = 09X)
  END White;

  PROCEDURE SkipSpace(line: ARRAY OF CHAR; VAR pos: INTEGER);
  BEGIN WHILE White(line[pos]) DO INC(pos) END
  END SkipSpace;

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
    m := Modules.root;
    WHILE (m # NIL) & (m.name # name) DO m := m.next END;
    IF m = NIL THEN Out.String("Unknown module: "); Out.String(name); Out.Ln END
    RETURN m
  END FindModule;

  PROCEDURE NextCommand(m: Modules.Module; VAR pos: INTEGER;
                        VAR name: Modules.ModuleName): Modules.Command;
    VAR ch: CHAR; n, offset: INTEGER; command: Modules.Command;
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
        command := SYSTEM.VAL(Modules.Command, m.code + offset)
      END
    END
    RETURN command
  END NextCommand;

  PROCEDURE ShowCommands(m: Modules.Module);
    VAR pos: INTEGER; command: Modules.Command;
  BEGIN
    pos := m.cmd; command := NextCommand(m, pos, commandName);
    IF command = NIL THEN Out.String("No commands"); Out.Ln END;
    WHILE command # NIL DO
      Out.String(commandName); Out.Ln;
      command := NextCommand(m, pos, commandName)
    END
  END ShowCommands;

  PROCEDURE Invoke(m: Modules.Module; wanted: Modules.ModuleName);
    VAR pos: INTEGER; command: Modules.Command;
  BEGIN
    pos := m.cmd; command := NextCommand(m, pos, commandName);
    WHILE (command # NIL) & (commandName # wanted) DO
      command := NextCommand(m, pos, commandName)
    END;
    IF command # NIL THEN command
    ELSE Out.String("Unknown command: "); Out.String(m.name); Out.Char(".");
      Out.String(wanted); Out.Ln
    END
  END Invoke;

  PROCEDURE Execute;
    VAR pos: INTEGER;
      m: Modules.Module; valid, show: BOOLEAN;
  BEGIN
    pos := 0; SkipSpace(line, pos);
    IF line[pos] # 0X THEN
      valid := ReadName(line, pos, first); show := FALSE;
      IF valid THEN
        IF line[pos] = "." THEN
          INC(pos); valid := ReadName(line, pos, second)
        ELSIF first = "ShowCommands" THEN
          SkipSpace(line, pos); valid := ReadName(line, pos, first);
          show := TRUE
        ELSE
          second := first; first := "Shell"
        END;
        SkipSpace(line, pos); valid := valid & (line[pos] = 0X);
        IF valid THEN
          m := FindModule(first);
          IF m # NIL THEN
            IF show THEN ShowCommands(m) ELSE Invoke(m, second) END
          END
        END
      END;
      IF ~valid THEN
        Out.String("Use ShowCommands <Module>, or [Module.]Command"); Out.Ln
      END
    END
  END Execute;

  PROCEDURE ExecuteLine*(text: ARRAY OF CHAR);
    VAR n: INTEGER;
  BEGIN
    IF ~running THEN
      n := 0;
      WHILE (n < LEN(text)) & (n < LEN(line)-1) & (text[n] # 0X) DO
        line[n] := text[n]; INC(n)
      END;
      IF (n < LEN(text)) & (text[n] = 0X) THEN
        line[n] := 0X; running := TRUE; Execute; running := FALSE
      END
    END
  END ExecuteLine;

  PROCEDURE Run*;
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
        ELSE line[len] := 0X; Execute
        END
      UNTIL FALSE
    END
  END Run;

BEGIN running := FALSE
END Shell.
