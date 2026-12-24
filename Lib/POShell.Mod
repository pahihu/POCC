MODULE POShell;
  IMPORT Out, Shell, Texts;

  TYPE Loader* = Shell.Loader;

  VAR
    Log*: Texts.Text;
    Par*: RECORD
      text*: Texts.Text;
      pos*: LONGINT
    END;
    logDesc, parDesc: Texts.TextDesc;
    logBuffer: ARRAY 2048 OF CHAR;
    commandLine: ARRAY 80 OF CHAR;
    writer: Texts.Writer;
    sink: Out.Writer;

  PROCEDURE SetLog*(text: Texts.Text);
  BEGIN
    Log := text;
    Texts.OpenWriter(writer, Log, Texts.Length(Log))
  END SetLog;

  PROCEDURE ResetLog*;
  BEGIN
    Log := Texts.TextView(logDesc);
    Texts.OpenArray(Log, logBuffer, 0);
    Texts.OpenWriter(writer, Log, 0)
  END ResetLog;

  PROCEDURE Write(ch: CHAR);
    VAR len: INTEGER;
  BEGIN
    len := Texts.Length(Log);
    IF writer.pos # len THEN Texts.OpenWriter(writer, Log, len) END;
    Texts.Write(writer, ch);
    IF sink # NIL THEN sink(ch) END
  END Write;

  PROCEDURE Init*(put: Out.Writer);
  BEGIN
    sink := put; Out.Init(Write)
  END Init;

  PROCEDURE SetParameters(text: ARRAY OF CHAR; pos: INTEGER);
    VAR n: INTEGER;
  BEGIN
    n := 0;
    WHILE (n < LEN(text)) & (n < LEN(commandLine)) & (text[n] # 0X) DO
      commandLine[n] := text[n]; INC(n)
    END;
    Texts.OpenArray(Par.text, commandLine, n); Par.pos := pos
  END SetParameters;

  PROCEDURE SetLoader*(proc: Loader);
  BEGIN Shell.SetLoader(proc)
  END SetLoader;

  PROCEDURE ShowModules*;
  BEGIN Shell.ShowModules
  END ShowModules;

  PROCEDURE ShowCommands*;
  BEGIN Shell.ShowCommands
  END ShowCommands;

  PROCEDURE Load*;
  BEGIN Shell.Load
  END Load;

  PROCEDURE ExecuteLine*(text: ARRAY OF CHAR);
  BEGIN Shell.ExecuteLineAs(text, "POShell", SetParameters)
  END ExecuteLine;

  PROCEDURE Run*;
  BEGIN Shell.RunAs("POShell", SetParameters)
  END Run;

BEGIN
  ResetLog; Par.text := Texts.TextView(parDesc);
  Texts.OpenArray(Par.text, commandLine, 0); Par.pos := 0; sink := NIL
END POShell.
