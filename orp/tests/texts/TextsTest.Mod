MODULE TextsTest;
  IMPORT Main, MainDebug, Files, T := Texts, D := FlatDrive, Out, UART;
  VAR sourceDesc, diskDesc: T.TextDesc;
    source, disk: T.Text; r: T.Reader; s: T.Scanner; w: T.Writer;
    data: ARRAY 512 OF CHAR; exact: ARRAY 2 OF CHAR;
    f: Files.File; ch: CHAR;

  PROCEDURE WriteSample(VAR W: T.Writer);
  BEGIN
    T.WriteString(W, "Module.Command "); T.Write(W, 22X);
    T.WriteString(W, "hello world"); T.Write(W, 22X); T.WriteLn(W);
    T.Write(W, 0AX); T.WriteInt(W, -80000000H, 12);
    T.WriteInt(W, 7FFFFFFFH, 11); T.WriteHex(W, -1); T.WriteString(W, "H ");
    T.WriteReal(W, 1.25E9, 12); T.Write(W, 09X);
    T.WriteRealFix(W, -0.125, 8, 3); T.Write(W, 0AX);
    T.WriteString(W, "- ;"); T.Write(W, 0X); T.Write(W, "Z");
    ASSERT(W.res = T.OK)
  END WriteSample;

  PROCEDURE CheckSample(text: T.Text);
  BEGIN
    T.OpenReader(r, text, 1); T.Read(r, ch);
    ASSERT((ch = "o") & ~r.eot & (T.Pos(r) = 2));
    T.OpenScanner(s, text, -1);
    T.Scan(s); ASSERT((s.class = T.Name) & (s.s = "Module.Command") & (s.len = 14));
    T.Scan(s); ASSERT((s.class = T.String) & (s.s = "hello world") & (s.len = 12));
    T.Scan(s); ASSERT((s.class = T.Int) & (s.i = -80000000H) & (s.line = 1));
    T.Scan(s); ASSERT((s.class = T.Int) & (s.i = 7FFFFFFFH));
    T.Scan(s); ASSERT(s.class = T.Name); (*hex literals must start with a decimal digit*)
    T.Scan(s); ASSERT((s.class = T.Real) & (ABS(s.x / 1.25E9 - 1.0) < 1.0E-6));
    T.Scan(s); ASSERT((s.class = T.Real) & (ABS(s.x + 0.125) < 1.0E-6));
    T.Scan(s); ASSERT((s.class = T.Char) & (s.c = "-") & (s.line = 2));
    T.Scan(s); ASSERT((s.class = T.Char) & (s.c = ";"));
    T.Scan(s); ASSERT((s.class = T.Char) & (s.c = 0X));
    T.Scan(s); ASSERT((s.class = T.Name) & (s.s = "Z") & s.eot & (s.res = T.OK));
    T.Scan(s); ASSERT((s.class = T.Inval) & (T.Pos(s) = T.Length(text)));
    T.OpenReader(r, text, 7FFFFFFFH); T.Read(r, ch);
    ASSERT(r.eot & (r.res = T.OK) & (ch = 0X))
  END CheckSample;

  PROCEDURE CheckBoundaries;
  BEGIN
    exact[0] := "a"; exact[1] := 0X; T.OpenArray(source, exact, 1);
    T.OpenWriter(w, source, 99); T.Write(w, "b"); T.Write(w, "c"); T.Write(w, "d");
    ASSERT((w.res = T.Full) & (w.pos = 2) & (T.Length(source) = 2) & (exact[0] = "a") & (exact[1] = "b"));
    T.OpenWriter(w, source, -1); T.Write(w, "X"); ASSERT((w.res = T.OK) & (exact[0] = "X") & (exact[1] = "b"));
    T.OpenArray(source, exact, 0); T.OpenReader(r, source, 1); T.Read(r, ch);
    ASSERT(r.eot & (r.res = T.OK) & (ch = 0X));
    T.OpenWriter(w, source, 0); T.WriteString(w, exact);
    ASSERT((w.res = T.OK) & (T.Length(source) = 2));

    T.OpenArray(source, data, 0); T.OpenWriter(w, source, 0);
    T.WriteString(w, "0FFFFFFFFH -0AH 2147483648 -2147483649 100000000H 1.0E+ 1.0E+39 ");
    T.WriteString(w, "LongIdentifier012345678901234567890123456789 ");
    T.Write(w, 22X); T.WriteString(w, "01234567890123456789012345678901");
    T.Write(w, 22X); T.Write(w, " ");
    T.Write(w, 22X); T.WriteString(w, "unterminated"); T.WriteLn(w);
    T.WriteString(w, "ok 1.0E-38 1.0E-999");
    T.OpenScanner(s, source, 0);
    T.Scan(s); ASSERT((s.class = T.Int) & (s.i = -1));
    T.Scan(s); ASSERT((s.class = T.Int) & (s.i = -10));
    T.Scan(s); ASSERT(s.class = T.Inval);
    T.Scan(s); ASSERT(s.class = T.Inval);
    T.Scan(s); ASSERT(s.class = T.Inval);
    T.Scan(s); ASSERT(s.class = T.Inval);
    T.Scan(s); ASSERT(s.class = T.Inval);
    T.Scan(s); ASSERT(s.class = T.Inval);
    T.Scan(s); ASSERT(s.class = T.Inval);
    T.Scan(s); ASSERT(s.class = T.Inval);
    T.Scan(s); ASSERT((s.class = T.Name) & (s.s = "ok") & (s.line = 1));
    T.Scan(s); ASSERT((s.class = T.Real) & (s.x = 0.0));
    T.Scan(s); ASSERT((s.class = T.Real) & (s.x = 0.0) & s.eot);
    T.OpenWriter(w, source, 0); T.WriteRealFix(w, 7F7FFFFFR, 9, 2);
    ASSERT((w.res = T.Range) & (w.pos = 0));
    T.OpenArray(source, data, 0); T.OpenWriter(w, source, 0);
    T.WriteRealFix(w, 8388609.0, 0, 0); T.Write(w, 0X);
    ASSERT((w.res = T.OK) & (data = "  8388609."));

    T.Open(disk, NIL); T.OpenReader(r, disk, 0); T.Read(r, ch);
    ASSERT(r.eot & (r.res = T.IOError));
    T.OpenWriter(w, disk, 0); T.Write(w, "x"); ASSERT(w.res = T.IOError)
  END CheckBoundaries;

  PROCEDURE CheckAppend;
    VAR targetDesc: T.TextDesc; target: T.Text;
  BEGIN
    target := T.TextView(targetDesc);
    T.OpenArray(source, data, 0); T.OpenWriter(w, source, 0);
    T.WriteString(w, "ABC");
    T.OpenArray(target, exact, 0); T.Append(target, w.buf);
    ASSERT((T.Length(target) = 2) & (exact[0] = "A") & (exact[1] = "B"));
    ASSERT((T.Length(source) = 1) & (data[0] = "C"));
    T.Open(disk, NIL); T.Append(disk, w.buf);
    ASSERT((T.Length(source) = 1) & (data[0] = "C"));
    T.OpenArray(target, exact, 0); T.Append(target, w.buf);
    ASSERT((T.Length(source) = 0) & (T.Length(target) = 1) & (exact[0] = "C"));
    T.Write(w, "D"); ASSERT((w.pos = 1) & (T.Length(source) = 1) & (data[0] = "D"));
    T.Append(source, w.buf);
    ASSERT((T.Length(source) = 2) & (data[0] = "D") & (data[1] = "D"))
  END CheckAppend;

  PROCEDURE CheckFile;
    VAR i, len: INTEGER;
  BEGIN
    Files.Init; ASSERT(D.res = D.OK);
    f := Files.New("sample.txt"); ASSERT(f # NIL); T.Open(disk, f);
    T.OpenWriter(w, disk, 0); WriteSample(w); len := w.pos;
    ASSERT(len = T.Length(source));
    T.OpenReader(r, disk, 0);
    FOR i := 0 TO len-1 DO T.Read(r, ch); ASSERT(ch = data[i]) END;
    CheckSample(disk);
    T.OpenWriter(w, disk, len); T.Write(w, "!");
    ASSERT((w.res = T.OK) & (w.pos = len+1));
    T.OpenReader(r, disk, len); T.Read(r, ch); ASSERT(ch = "!");
    Files.Register(f); ASSERT(D.res = D.OK);
    Files.Close(f); ASSERT(D.res = D.OK);
    T.Open(disk, Files.Old("sample.txt"));
    T.OpenReader(r, disk, len-1); T.Read(r, ch); ASSERT(ch = "Z");
    T.Read(r, ch); ASSERT(ch = "!");
    T.Read(r, ch); ASSERT(r.eot & (r.res = T.OK));
    T.OpenWriter(w, disk, len+1);
    FOR i := len+1 TO 1022 DO T.Write(w, " ") END;
    T.WriteString(w, "ab cd"); ASSERT((w.res = T.OK) & (w.pos = 1028));
    T.OpenReader(r, disk, 1022); T.OpenScanner(s, disk, 1023);
    T.Scan(s); ASSERT((s.class = T.Name) & (s.s = "ab"));
    T.Read(r, ch); ASSERT(ch = " "); T.Read(r, ch); ASSERT(ch = "a");
    T.Scan(s); ASSERT((s.class = T.Name) & (s.s = "cd") & s.eot);
    T.Read(r, ch); ASSERT(ch = "b");
    T.OpenArray(source, exact, 0); T.Append(source, w.buf);
    ASSERT((T.Length(source) = 2) & (exact[0] = "M") & (exact[1] = "o"));
    ASSERT(T.Length(disk) = 1028);
    Files.Close(Files.Old("sample.txt")); ASSERT(D.res = D.OK)
  END CheckFile;

BEGIN
  Out.Init(UART.PutCh);
  source := T.TextView(sourceDesc); disk := T.TextView(diskDesc);
  CheckBoundaries; CheckAppend;
  T.OpenArray(source, data, 0); T.OpenWriter(w, source, 0); WriteSample(w);
  CheckSample(source); CheckFile;
  Out.String("TextsTest PASS"); Out.Ln; Main.Abort
END TextsTest.
