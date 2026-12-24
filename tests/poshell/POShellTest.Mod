MODULE POShellTest;
  IMPORT Main, UART, Out, MainDebug, Input, FlatDrive, Files, Texts, Shell,
    POShell;

  VAR captured: ARRAY 4096 OF CHAR;
    logData: ARRAY 8 OF CHAR;
    sourceData: ARRAY 8 OF CHAR;
    interactive: ARRAY 96 OF CHAR;
    count, next, calls, loads: INTEGER;

  PROCEDURE Capture(ch: CHAR);
  BEGIN
    ASSERT(count < LEN(captured)); captured[count] := ch; INC(count)
  END Capture;

  PROCEDURE Get(): CHAR;
    VAR ch: CHAR;
  BEGIN
    ASSERT(next < LEN(interactive)); ch := interactive[next]; INC(next)
    RETURN ch
  END Get;

  PROCEDURE Ready(): BOOLEAN;
  BEGIN RETURN TRUE
  END Ready;

  PROCEDURE Load(name: ARRAY OF CHAR);
  BEGIN ASSERT(name = "Sample"); INC(loads)
  END Load;

  PROCEDURE CheckArgs*;
    VAR s: Texts.Scanner;
  BEGIN
    INC(calls);
    Texts.OpenScanner(s, POShell.Par.text, POShell.Par.pos);
    Texts.Scan(s); ASSERT((s.class = Texts.Name) & (s.s = "arg1"));
    Texts.Scan(s); ASSERT((s.class = Texts.Int) & (s.i = 42));
    Texts.Scan(s); ASSERT((s.class = Texts.String) & (s.s = "arg 3"));
    Texts.Scan(s); ASSERT((s.class = Texts.Char) & (s.c = "/"));
    Texts.Scan(s); ASSERT((s.class = Texts.Name) & (s.s = "opt"));
    Texts.Scan(s); ASSERT(s.eot);
    Out.String("args"); Out.Ln
  END CheckArgs;

  PROCEDURE Finish*;
  BEGIN
    ASSERT(calls = 2);
    ASSERT(POShell.Par.pos = Texts.Length(POShell.Par.text));
    ASSERT(count = Texts.Length(POShell.Log));
    Out.Init(UART.PutCh); Out.String("POShellTest PASS"); Out.Ln; Main.Abort
  END Finish;

  PROCEDURE CheckCommands;
    VAR start, size, i: INTEGER;
  BEGIN
    start := count;
    Shell.ExecuteLine("ShowCommands POShellTest");
    size := count - start; ASSERT(size > 0);
    Shell.ExecuteLine("Shell.ShowCommands POShellTest");
    POShell.ExecuteLine("ShowCommands POShellTest"); ASSERT(POShell.Par.pos = 13);
    POShell.ExecuteLine("POShell.ShowCommands POShellTest");
    ASSERT(count = start + 4 * size);
    FOR i := size TO 4 * size - 1 DO
      ASSERT(captured[start + i] = captured[start + i MOD size])
    END;

    POShell.SetLoader(Load);
    POShell.ExecuteLine("Load Sample"); ASSERT((loads = 1) & (POShell.Par.pos = 5));
    Shell.ExecuteLine("Shell.Load Sample"); ASSERT(loads = 2);
    POShell.ExecuteLine("POShell.Load Sample"); ASSERT(loads = 3);
    POShell.ExecuteLine("Load Sample junk");
    Shell.ExecuteLine("Load Sample.Other");
    Shell.ExecuteLine("Load"); ASSERT(loads = 3)
  END CheckCommands;

  PROCEDURE CheckLog;
    VAR r: Texts.Reader; w: Texts.Writer; t, source: Texts.Text;
      targetDesc, sourceDesc: Texts.TextDesc;
      f: Files.File; i: INTEGER; ch: CHAR;
  BEGIN
    t := Texts.TextView(targetDesc); source := Texts.TextView(sourceDesc);
    Texts.OpenArray(t, logData, 2); logData[0] := "x"; logData[1] := "y";
    POShell.SetLog(t); Out.String("abcd");
    ASSERT((POShell.Log = t) & (Texts.Length(t) = 6));
    Texts.OpenReader(r, POShell.Log, 0);
    FOR i := 0 TO 5 DO Texts.Read(r, ch); ASSERT(ch = logData[i]) END;
    ASSERT((logData[0] = "x") & (logData[5] = "d"));
    Texts.OpenArray(source, sourceData, 0); Texts.OpenWriter(w, source, 0);
    ASSERT(w.buf = source); Texts.WriteString(w, "e");
    Texts.Append(POShell.Log, w.buf); ASSERT(Texts.Length(source) = 0);
    Out.String("fg");
    ASSERT((Texts.Length(POShell.Log) = 8) & (logData[6] = "e") & (logData[7] = "f"));
    ASSERT(captured[count-1] = "g");

    FlatDrive.Mount; ASSERT(FlatDrive.res = FlatDrive.OK);
    f := Files.New("poshell.log"); ASSERT(f # NIL);
    Texts.Open(t, f); Texts.OpenWriter(w, t, 0); Texts.WriteString(w, "old");
    POShell.SetLog(t);
    Texts.OpenWriter(w, source, 0); Texts.WriteString(w, "new");
    Texts.Append(POShell.Log, w.buf); ASSERT(Texts.Length(source) = 0);
    Texts.Write(w, "!");
    Texts.Append(POShell.Log, w.buf); Out.Char("?");
    ASSERT(Texts.Length(POShell.Log) = 8);
    Texts.OpenReader(r, POShell.Log, 3);
    Texts.Read(r, ch); ASSERT(ch = "n");
    Texts.Read(r, ch); ASSERT(ch = "e");
    Texts.Read(r, ch); ASSERT(ch = "w");
    Texts.Read(r, ch); ASSERT(ch = "!");
    Texts.Read(r, ch); ASSERT(ch = "?");
    POShell.ResetLog; Files.Register(f); ASSERT(FlatDrive.res = FlatDrive.OK);
    Files.Close(f)
  END CheckLog;

BEGIN
  count := 0; calls := 0; loads := 0;
  POShell.Init(Capture);
  CheckLog; POShell.ResetLog; count := 0;
  Shell.ExecuteLine("POShellTest.CheckArgs arg1 42");
  ASSERT(calls = 0);
  POShell.ExecuteLine($2020504F5368656C6C546573742E436865636B41726773206172673120343220226172672033222F6F707400$);
  ASSERT(calls = 1);
  CheckCommands;
  POShell.ExecuteLine("ShowModules");
  POShell.ExecuteLine("POShellTest.CheckArgs.bad"); ASSERT(calls = 1);
  ASSERT(count = Texts.Length(POShell.Log));
  interactive := $504F5368656C6C546573742E436865636B41726773206172673120343220226172672033222F6F70740D0A504F5368656C6C546573742E46696E6973680D00$;
  (*Use a full argument-bearing line before Finish in the serial path.*)
  next := 0;
  Input.Init(Get, Ready);
  POShell.Run
END POShellTest.
