MODULE SEditor;
  IMPORT VT := VT100, Shell, Out, Main, COberon, Files, Dir := FlatDir, Drive := FlatDrive, SYSTEM;

  CONST
    DefaultCapacity* = 4096; MaxCapacity = 800000H; Height = VT.Rows - 1; Width = VT.Columns;
    LF = 0AX; CR = 0DX; Tab = 09X;
    NoDamage = MaxCapacity + 2;

  TYPE
    (*Address view only. All access stays within the configured capacity.*)
    Buffer = POINTER TO RECORD bytes: ARRAY MaxCapacity OF BYTE END;
    State = RECORD
      len, pos, version: INTEGER
    END;

  VAR
    defaultWorkspace: ARRAY 3 * DefaultCapacity OF CHAR;
    buffers: ARRAY 2 OF Buffer;
    capacity: INTEGER;
    session: BOOLEAN;
    states: ARRAY 2 OF State;
    active, serial, saved: INTEGER;
    undo, changed, editing, quit, afterCR, redrawTail, info: BOOLEAN;
    filename: Dir.Name;
    eol: ARRAY 2 OF BYTE;
    eolSize: INTEGER;
    top, left, damage: INTEGER;
    message: ARRAY 64 OF CHAR;
    yank: Buffer;
    yankSize: INTEGER;
    yankLine: BOOLEAN;
    pattern: ARRAY 80 OF CHAR;
    searchDir, mark, previous, findKey, findDir: INTEGER;
    keys, repeatKeys: ARRAY 256 OF BYTE;
    keyCount, repeatCount, replay: INTEGER;
    replaying: BOOLEAN;

  PROCEDURE Bind(address, len: INTEGER);
  BEGIN
    buffers[0] := SYSTEM.VAL(Buffer, address);
    buffers[1] := SYSTEM.VAL(Buffer, address + len);
    yank := SYSTEM.VAL(Buffer, address + 2*len);
    capacity := len
  END Bind;

  PROCEDURE Init*(VAR workspace: ARRAY OF CHAR): BOOLEAN;
    VAR len: INTEGER; ok: BOOLEAN;
  BEGIN
    len := LEN(workspace) DIV 3;
    ok := ~session & (len > 0) & (len <= MaxCapacity);
    IF ok THEN Bind(SYSTEM.ADR(workspace), len) END
    RETURN ok
  END Init;

  PROCEDURE UseDefault*;
  BEGIN
    IF ~session THEN Bind(SYSTEM.ADR(defaultWorkspace), DefaultCapacity) END
  END UseDefault;

  PROCEDURE Min(a, b: INTEGER): INTEGER;
  BEGIN IF b < a THEN a := b END
    RETURN a
  END Min;

  PROCEDURE Max(a, b: INTEGER): INTEGER;
  BEGIN IF b > a THEN a := b END
    RETURN a
  END Max;

  PROCEDURE At(p: INTEGER): CHAR;
  BEGIN RETURN CHR(buffers[active].bytes[p])
  END At;

  PROCEDURE Break(ch: CHAR): BOOLEAN;
  BEGIN RETURN (ch = CR) OR (ch = LF)
  END Break;

  PROCEDURE Checkpoint(p: INTEGER);
  BEGIN
    IF (p MOD 256 = 0) & (COberon.CurTask # NIL) THEN COberon.Pause END
  END Checkpoint;

  PROCEDURE Copy(dst, src: Buffer; d, s, count: INTEGER);
    VAR i: INTEGER;
  BEGIN
    ASSERT((count >= 0) & (d >= 0) & (s >= 0) & (d+count <= capacity) & (s+count <= capacity));
    IF (dst = src) & (d > s) THEN
      FOR i := count-1 TO 0 BY -1 DO dst.bytes[d+i] := src.bytes[s+i]; Checkpoint(i) END
    ELSE
      FOR i := 0 TO count-1 DO dst.bytes[d+i] := src.bytes[s+i]; Checkpoint(i) END
    END
  END Copy;

  PROCEDURE LineStart(p: INTEGER): INTEGER;
  BEGIN
    WHILE (p > 0) & ~Break(At(p-1)) DO DEC(p); Checkpoint(p) END
    RETURN p
  END LineStart;

  PROCEDURE LineEnd(p: INTEGER): INTEGER;
  BEGIN
    WHILE (p < states[active].len) & ~Break(At(p)) DO INC(p); Checkpoint(p) END
    RETURN p
  END LineEnd;

  PROCEDURE NextLine(p: INTEGER): INTEGER;
  BEGIN
    p := LineEnd(p);
    IF p < states[active].len THEN
      INC(p);
      IF (At(p-1) = CR) & (p < states[active].len) & (At(p) = LF) THEN INC(p) END;
      Checkpoint(p DIV 2)
    END
    RETURN p
  END NextLine;

  PROCEDURE PrevLine(p: INTEGER): INTEGER;
  BEGIN
    IF p > 0 THEN
      DEC(p);
      IF (At(p) = LF) & (p > 0) & (At(p-1) = CR) THEN DEC(p) END;
      p := LineStart(p); Checkpoint(p DIV 2)
    END
    RETURN p
  END PrevLine;

  PROCEDURE NormalPosition(p: INTEGER): INTEGER;
    VAR start: INTEGER;
  BEGIN
    start := LineStart(p);
    IF (p = states[active].len) & (start = p) & (p > 0) THEN
      start := PrevLine(p); p := LineEnd(start)
    END;
    IF (p > start) & ((p = states[active].len) OR Break(At(p))) THEN DEC(p) END
    RETURN p
  END NormalPosition;

  PROCEDURE Column(start, p: INTEGER): INTEGER;
    VAR i, col: INTEGER;
  BEGIN
    col := 0;
    FOR i := start TO p-1 DO
      Checkpoint(i);
      IF At(i) = Tab THEN col := (col DIV 8 + 1) * 8 ELSE INC(col) END
    END
    RETURN col
  END Column;

  PROCEDURE Damaged(p: INTEGER);
  BEGIN
    p := LineStart(p);
    IF (damage # NoDamage) & (damage # p) THEN redrawTail := TRUE END;
    damage := Min(damage, p)
  END Damaged;

  PROCEDURE Redraw;
  BEGIN damage := 0; redrawTail := TRUE
  END Redraw;

  PROCEDURE BeginChange(p: INTEGER);
    VAR other: INTEGER;
  BEGIN
    IF ~changed THEN
      other := 1 - active;
      Copy(buffers[other], buffers[active], 0, 0, states[active].len);
      states[other] := states[active];
      INC(serial); states[active].version := serial; undo := TRUE; changed := TRUE
    END;
    Damaged(p)
  END BeginChange;

  PROCEDURE Splice(first, last, count: INTEGER);
    (*Open count bytes where [first, last) was. The caller fills the hole.*)
    VAR shift: INTEGER;
  BEGIN
    IF (first # last) OR (count # 0) THEN
      BeginChange(first);
      IF last > LineEnd(first) THEN redrawTail := TRUE END;
      shift := count - (last - first);
      IF shift # 0 THEN Copy(buffers[active], buffers[active], last+shift, last, states[active].len-last) END;
      INC(states[active].len, shift);
      IF mark >= first THEN
        IF mark < last THEN mark := first ELSE INC(mark, shift) END
      END;
      previous := -1
    END;
    states[active].pos := first
  END Splice;

  PROCEDURE PutBreak(p: INTEGER);
  BEGIN
    buffers[active].bytes[p] := eol[0];
    IF eolSize = 2 THEN buffers[active].bytes[p+1] := eol[1] END
  END PutBreak;

  PROCEDURE InsertBreak(p: INTEGER): BOOLEAN;
    VAR ok: BOOLEAN;
  BEGIN
    ok := states[active].len <= capacity - eolSize;
    IF ok THEN Splice(p, p, eolSize); PutBreak(p); redrawTail := TRUE ELSE message := "Buffer full"; VT.Bell END
    RETURN ok
  END InsertBreak;

  PROCEDURE BeginStatus;
  BEGIN VT.Move(VT.Rows, 1); VT.Reverse(TRUE); VT.EraseLine
  END BeginStatus;

  PROCEDURE Status(text: ARRAY OF CHAR);
  BEGIN BeginStatus; Out.String(text); VT.Reverse(FALSE)
  END Status;

  PROCEDURE RenderLine(row, p: INTEGER);
    VAR col, stop, next, i: INTEGER; ch: CHAR;
  BEGIN
    VT.Move(row, 1); VT.EraseLine; stop := states[active].len; col := 0;
    WHILE (p < stop) & (col < left + Width) & ~Break(At(p)) DO
      ch := At(p); INC(p); Checkpoint(p);
      IF ch = Tab THEN
        next := (col DIV 8 + 1) * 8;
        FOR i := Max(col, left) TO Min(next, left + Width)-1 DO Out.Char(" ") END;
        col := next
      ELSE
        IF col >= left THEN Out.Char(ch) END; INC(col)
      END
    END
  END RenderLine;

  PROCEDURE FileStatus;
    VAR n, p, row, total: INTEGER;
  BEGIN
    p := 0; row := 1; total := 1; n := states[active].len;
    WHILE p < n DO
      p := NextLine(p);
      IF p < n THEN
        INC(total);
        IF p <= states[active].pos THEN INC(row) END
      END
    END;
    BeginStatus; Out.String(filename);
    IF states[active].version # saved THEN Out.String(" [+]") END;
    Out.String("  line "); Out.Int(row, 0); Out.String(" of "); Out.Int(total, 0);
    VT.Reverse(FALSE)
  END FileStatus;

  PROCEDURE Draw;
    VAR p, start, col, row, cursorRow, n, end, oldLeft, oldTop: INTEGER;
  BEGIN
    p := states[active].pos; start := LineStart(p); col := Column(start, p);
    oldLeft := left; oldTop := top; n := states[active].len;
    IF start < top THEN top := start END;
    IF damage <= top THEN top := LineStart(Min(top, n)) END;
    end := top; cursorRow := 1;
    WHILE end < start DO
      end := NextLine(end); INC(cursorRow);
      IF cursorRow > Height THEN top := NextLine(top); DEC(cursorRow) END
    END;
    IF col < left THEN left := (col DIV 8) * 8
    ELSIF col >= left + Width THEN left := ((col - Width) DIV 8 + 1) * 8
    END;
    IF (left # oldLeft) OR (top # oldTop) THEN Redraw END;
    p := top;
    FOR row := 1 TO Height DO
      IF (p = damage) OR (redrawTail & (p >= damage)) THEN
        IF (p < n) OR (p = start) THEN RenderLine(row, p)
        ELSE VT.Move(row, 1); VT.EraseLine; Out.Char("~")
        END
      END;
      IF p < n THEN
        end := NextLine(p);
        IF (end = n) & ~Break(At(n-1)) THEN p := n+1 ELSE p := end END
      ELSE p := n+1
      END
    END;
    damage := NoDamage; redrawTail := FALSE;
    IF info THEN FileStatus
    ELSIF message[0] # 0X THEN Status(message)
    ELSIF editing THEN Status("-- INSERT --")
    ELSE
      BeginStatus; Out.String(filename);
      IF states[active].version # saved THEN Out.String(" [+]") END;
      Out.String("  ? status  :w save  q quit"); VT.Reverse(FALSE)
    END;
    VT.Move(cursorRow, col-left+1)
  END Draw;

  PROCEDURE Key(): INTEGER;
    VAR key: INTEGER;
  BEGIN
    IF replaying THEN
      key := VT.Escape;
      IF replay < repeatCount THEN
        key := repeatKeys[replay]; INC(replay);
        IF key >= 128 THEN INC(key, VT.Up - 128) END
      END
    ELSE
      key := VT.ReadKey();
      IF afterCR & (key = ORD(LF)) THEN key := VT.ReadKey() END;
      afterCR := key = ORD(CR);
      IF keyCount < LEN(keys) THEN
        IF key < 128 THEN keys[keyCount] := key
        ELSIF key >= VT.Up THEN keys[keyCount] := key - VT.Up + 128
        ELSE keys[keyCount] := VT.Unknown - VT.Up + 128
        END
      END;
      INC(keyCount)
    END
    RETURN key
  END Key;

  PROCEDURE Prompt(label: CHAR; VAR text: ARRAY OF CHAR): BOOLEAN;
    VAR key, n, overflow: INTEGER;
  BEGIN
    n := 0; overflow := 0;
    REPEAT
      VT.Move(VT.Rows, 1); VT.EraseLine; Out.Char(label); text[n] := 0X; Out.String(text);
      key := Key();
      IF (key = 8) OR (key = 127) THEN
        IF overflow > 0 THEN DEC(overflow) ELSIF n > 0 THEN DEC(n) END
      ELSIF (key >= 32) & (key <= 126) THEN
        IF n < LEN(text)-1 THEN text[n] := CHR(key); INC(n)
        ELSE INC(overflow); VT.Bell
        END
      END
    UNTIL (key = VT.Escape) OR (key = 13) OR (key = 10);
    text[n] := 0X
    RETURN (key # VT.Escape) & (overflow = 0)
  END Prompt;

  PROCEDURE Confirm(text: ARRAY OF CHAR): BOOLEAN;
  BEGIN Status(text)
    RETURN Key() = ORD("y")
  END Confirm;

  PROCEDURE Discard(): BOOLEAN;
    VAR allow: BOOLEAN;
  BEGIN
    allow := states[active].version = saved;
    IF ~allow THEN allow := Confirm("Discard changes? (y/N)") END
    RETURN allow
  END Discard;

  PROCEDURE ReadFile(name: ARRAY OF CHAR; VAR len: INTEGER; missingOK: BOOLEAN): BOOLEAN;
    VAR desc: Files.FileDesc; f: Files.File; r: Files.Rider; i, slot: INTEGER; ok: BOOLEAN;
  BEGIN
    len := 0; ok := FALSE; slot := 1-active;
    Main.EnterMemory; f := Files.OpenReader(desc, name);
    IF f = NIL THEN
      IF missingOK & (Drive.res = Drive.NotFound) THEN ok := TRUE; message := "New file"
      ELSE message := "Cannot open file"
      END
    ELSE
      len := Files.Length(f);
      IF len > capacity THEN message := "File exceeds editor capacity"
      ELSE
        undo := FALSE; Files.Set(r, f, 0); Files.ReadBytes(r, buffers[slot].bytes, len);
        ok := r.res = 0; i := 0;
        WHILE ok & (i < len) DO
          ok := ((buffers[slot].bytes[i] = 9) OR (buffers[slot].bytes[i] = 10) OR (buffers[slot].bytes[i] = 13)) OR
                ((buffers[slot].bytes[i] >= 32) & (buffers[slot].bytes[i] <= 126));
          INC(i)
        END;
        IF r.res # 0 THEN message := "Read failed"
        ELSIF ~ok THEN message := "File is not ASCII text"
        END
      END;
      Files.CloseReader(desc)
    END;
    Main.LeaveMemory
    RETURN ok
  END ReadFile;

  PROCEDURE Open(name: Dir.Name): BOOLEAN;
    VAR len, i: INTEGER; ok: BOOLEAN;
  BEGIN
    ok := Dir.NameOK(name);
    IF ~ok THEN message := "Invalid filename"
    ELSE
      ok := ReadFile(name, len, TRUE);
      IF ok THEN
        filename := name; active := 1-active; states[active].len := len;
        states[active].pos := 0; INC(serial); states[active].version := serial; saved := serial;
        undo := FALSE; repeatCount := 0; mark := -1; previous := -1;
        top := 0; left := 0; Redraw; eol[0] := ORD(LF); eolSize := 1;
        i := LineEnd(0);
        IF i < len THEN
          eol[0] := ORD(At(i));
          IF (At(i) = CR) & (i+1 < len) & (At(i+1) = LF) THEN
            eol[1] := ORD(LF); eolSize := 2
          END
        END
      END
    END
    RETURN ok
  END Open;

  PROCEDURE Save(name: Dir.Name; first, last: INTEGER): BOOLEAN;
    VAR f: Files.File; r: Files.Rider; block: ARRAY 256 OF BYTE;
      ok, proceed, entire: BOOLEAN; sector, slot, count, i: INTEGER;
  BEGIN
    ok := FALSE; proceed := Dir.NameOK(name);
    entire := (first = 0) & (last = states[active].len);
    IF ~proceed THEN message := "Invalid filename"
    ELSIF name # filename THEN
      Main.EnterMemory; Drive.SetResult(Drive.OK);
      proceed := Dir.FindExact(name, sector, slot); Main.LeaveMemory;
      IF proceed THEN proceed := Confirm("Overwrite file? (y/N)")
      ELSE proceed := Drive.res = Drive.NotFound
      END;
    ELSIF ~entire THEN proceed := Confirm("Write partial buffer to current file? (y/N)")
    END;
    IF proceed THEN
      (*The staged write and directory commit must finish before yielding.*)
      Main.EnterMemory;
      f := Files.New(name);
      IF f # NIL THEN
        Files.Set(r, f, 0);
        IF entire THEN Files.WriteBytes(r, buffers[active].bytes, last)
        ELSE
          WHILE (first < last) & (r.res = 0) & (Drive.res = Drive.OK) DO
            count := Min(last-first, LEN(block));
            FOR i := 0 TO count-1 DO block[i] := buffers[active].bytes[first+i] END;
            Files.WriteBytes(r, block, count); INC(first, count)
          END
        END;
        IF (r.res = 0) & (Drive.res = Drive.OK) THEN
          Files.Register(f); ok := Drive.res = Drive.OK
        END;
        IF ~ok THEN Files.DiscardStaged(f) END
      END;
      Main.LeaveMemory;
      IF ok THEN
        IF (name = filename) & entire THEN saved := states[active].version END;
        message := "Written"
      ELSE message := "Write failed"
      END
    ELSIF message[0] = 0X THEN message := "File not written"
    END
    RETURN ok
  END Save;

  PROCEDURE SaveAll(): BOOLEAN;
  BEGIN RETURN Save(filename, 0, states[active].len)
  END SaveAll;

  PROCEDURE Insert;
    VAR key, p, first: INTEGER;
  BEGIN
    editing := TRUE; message := ""; Draw;
    REPEAT
      key := Key(); p := states[active].pos;
      IF (key = 8) OR (key = 127) THEN
        IF p > 0 THEN
          first := p-1;
          IF (At(first) = LF) & (first > 0) & (At(first-1) = CR) THEN DEC(first) END;
          Splice(first, p, 0)
        END
      ELSIF (key = 13) OR (key = 10) THEN
        IF InsertBreak(p) THEN INC(states[active].pos, eolSize) END
      ELSIF (key = 9) OR ((key >= 32) & (key <= 126)) THEN
        IF states[active].len < capacity THEN
          Splice(p, p, 1); buffers[active].bytes[p] := key; INC(states[active].pos)
        ELSE message := "Buffer full"; VT.Bell
        END
      ELSIF key = VT.Left THEN states[active].pos := Max(LineStart(p), p-1)
      ELSIF key = VT.Right THEN states[active].pos := Min(LineEnd(p), p+1)
      ELSIF key = VT.Home THEN states[active].pos := LineStart(p)
      ELSIF key = VT.End THEN states[active].pos := LineEnd(p)
      END;
      IF (key # VT.Escape) & ~replaying THEN Draw END
    UNTIL key = VT.Escape;
    editing := FALSE;
    p := states[active].pos;
    IF p > LineStart(p) THEN DEC(p) END;
    IF (p = states[active].len) & (p = LineStart(p)) THEN Damaged(p) END;
    states[active].pos := NormalPosition(p)
  END Insert;

  PROCEDURE White(ch: CHAR): BOOLEAN;
  BEGIN RETURN (ch = " ") OR (ch = Tab) OR Break(ch)
  END White;

  PROCEDURE Word(p, count, dir: INTEGER): INTEGER;
    VAR n: INTEGER;
  BEGIN
    n := states[active].len;
    WHILE (count > 0) & ((dir > 0) & (p < n) OR (dir < 0) & (p > 0)) DO
      IF dir > 0 THEN
        WHILE (p < n) & ~White(At(p)) DO INC(p); Checkpoint(p) END;
        WHILE (p < n) & White(At(p)) DO INC(p); Checkpoint(p) END
      ELSIF p > 0 THEN
        DEC(p);
        WHILE (p > 0) & White(At(p)) DO DEC(p); Checkpoint(p) END;
        WHILE (p > 0) & ~White(At(p-1)) DO DEC(p); Checkpoint(p) END
      END;
      DEC(count)
    END
    RETURN p
  END Word;

  PROCEDURE FindText(p, count: INTEGER): INTEGER;
    VAR n, len, i, tries, pos, work: INTEGER; found: BOOLEAN;
  BEGIN
    len := 0; WHILE pattern[len] # 0X DO INC(len) END;
    n := states[active].len; work := 0;
    IF (len > 0) & (n >= len) THEN
      WHILE count > 0 DO
        pos := p; found := FALSE; tries := n;
        WHILE (tries > 0) & ~found DO
          pos := (pos + searchDir) MOD n; DEC(tries); INC(work);
          IF work = 128 THEN work := 0; IF COberon.CurTask # NIL THEN COberon.Pause END END;
          IF pos + len <= n THEN
            i := 0; WHILE (i < len) & (At(pos+i) = pattern[i]) DO INC(i) END;
            found := i = len
          END
        END;
        IF found THEN p := pos ELSE count := 1; message := "Pattern not found" END;
        DEC(count)
      END
    ELSE message := "Pattern not found"
    END
    RETURN p
  END FindText;

  PROCEDURE FindChar(p, count: INTEGER): INTEGER;
    VAR first, last, q: INTEGER;
  BEGIN
    first := LineStart(p); last := LineEnd(p); q := p;
    IF findDir # 0 THEN
      WHILE count > 0 DO
        INC(q, findDir);
        WHILE (q >= first) & (q < last) & (At(q) # CHR(findKey)) DO INC(q, findDir); Checkpoint(q) END;
        IF (q >= first) & (q < last) THEN p := q; DEC(count) ELSE count := 0; VT.Bell END
      END
    END
    RETURN p
  END FindChar;

  PROCEDURE Vertical(p, count, dir: INTEGER): INTEGER;
    VAR q, next: INTEGER;
  BEGIN
    q := LineStart(p);
    WHILE count > 0 DO
      IF dir < 0 THEN next := PrevLine(q)
      ELSE
        next := NextLine(q);
        IF next = states[active].len THEN next := q END
      END;
      IF next = q THEN count := 0 ELSE q := next; DEC(count) END
    END
    RETURN q
  END Vertical;

  PROCEDURE Motion(key, count, op: INTEGER; VAR p: INTEGER; VAR whole: BOOLEAN): BOOLEAN;
    VAR ok: BOOLEAN; n, start, end, col, original, ch: INTEGER; text: ARRAY 80 OF CHAR;
  BEGIN
    n := Max(count, 1); original := p; start := LineStart(p); end := LineEnd(p);
    whole := FALSE; ok := TRUE;
    IF key = VT.Left THEN key := ORD("h")
    ELSIF key = VT.Right THEN key := ORD("l")
    ELSIF key = VT.Up THEN key := ORD("k")
    ELSIF key = VT.Down THEN key := ORD("j")
    ELSIF key = VT.Home THEN key := ORD("0")
    ELSIF key = VT.End THEN key := ORD("$")
    ELSIF key = VT.PageUp THEN key := 21; count := Height; n := Height
    ELSIF key = VT.PageDown THEN key := 4; count := Height; n := Height
    END;
    IF (key = op) & (op # 0) THEN p := Vertical(p, n-1, 1); whole := TRUE
    ELSE
      IF (key = ORD("h")) OR (key = 8) THEN p := Max(start, p-n)
      ELSIF (key = ORD("l")) OR (key = ORD(" ")) THEN p := Min(end, p+n)
      ELSIF (key = ORD("0")) THEN p := start
      ELSIF (key = ORD("$")) THEN p := LineEnd(Vertical(p, n-1, 1))
      ELSIF (key = ORD("j")) OR (key = ORD("k")) THEN
        col := p-start;
        IF key = ORD("j") THEN p := Vertical(p, n, 1) ELSE p := Vertical(p, n, -1) END;
        p := Min(p+col, LineEnd(p))
      ELSIF (key = 13) OR (key = ORD("-")) OR (key = 4) OR (key = 21) THEN
        IF (key = 4) OR (key = 21) THEN
          IF count = 0 THEN n := Height DIV 2 END
        END;
        IF (key = 45) OR (key = 21) THEN p := Vertical(p, n, -1)
        ELSE p := Vertical(p, n, 1)
        END;
        whole := TRUE
      ELSIF (key = ORD("g")) THEN
        IF count = 0 THEN p := LineStart(NormalPosition(states[active].len))
        ELSE p := Vertical(0, n-1, 1)
        END;
        whole := TRUE
      ELSIF (key = ORD("H")) OR (key = ORD("L")) OR (key = ORD("M")) THEN
        IF key = ORD("L") THEN n := Max(1, Height+1-n)
        ELSIF key = ORD("M") THEN n := (Height+1) DIV 2
        END;
        p := Vertical(top, n-1, 1); whole := TRUE
      ELSIF (key = ORD("b")) OR (key = ORD("w")) THEN
        IF key = ORD("b") THEN
          p := Word(p, n, -1); IF op # 0 THEN p := Max(start, p) END
        ELSE
          p := Word(p, n, 1);
          IF op # 0 THEN p := Min(end, p) END;
          IF op = ORD("c") THEN
            WHILE (p > original) & White(At(p-1)) DO DEC(p) END
          END
        END
      ELSIF (key = ORD("f")) OR (key = ORD("F")) OR (key = ORD(";")) THEN
        IF key # ORD(";") THEN
          ch := Key();
          IF (ch = 9) OR ((ch >= 32) & (ch <= 126)) THEN
            findKey := ch; findDir := 1;
            IF key = ORD("F") THEN findDir := -1 END
            ELSE ok := FALSE
            END
          END;
          IF ok THEN p := FindChar(p, n); ok := p # original END
      ELSIF (key = ORD("/")) OR (key = ORD("\")) OR (key = ORD("n")) THEN
          IF key # ORD("n") THEN
            ok := Prompt(CHR(key), text);
            IF ok THEN
              IF text[0] # 0X THEN pattern := text END;
              IF key = ORD("/") THEN searchDir := 1 ELSE searchDir := -1 END
            END
          END;
          IF ok THEN p := FindText(p, n); ok := message[0] = 0X END
      ELSIF (key = 39) OR (key = 96) THEN
          IF key = 39 THEN p := mark ELSE p := previous END;
          IF p < 0 THEN p := original; ok := FALSE ELSE whole := op # 0 END
      ELSE ok := FALSE
      END
    END
    RETURN ok
  END Motion;

  PROCEDURE Operate(op, key, count: INTEGER);
    VAR p, q, first, last, i: INTEGER; whole: BOOLEAN;
  BEGIN
    p := states[active].pos; q := p;
    IF Motion(key, count, op, q, whole) THEN
      first := Min(p, q); last := Max(p, q);
      IF whole THEN first := LineStart(first); last := NextLine(last) END;
      IF (first < last) OR (op = ORD("c")) THEN
        yankSize := last-first; yankLine := whole;
        Copy(yank, buffers[active], 0, first, yankSize);
        IF op # ORD("y") THEN
          IF (op = ORD("c")) & whole & (last > first) THEN
            (*Keep the last selected line's terminator, if present.*)
            i := last;
            IF Break(At(i-1)) THEN
              DEC(i);
              IF (At(i) = LF) & (i > first) & (At(i-1) = CR) THEN DEC(i) END
            END;
            last := i
          END;
          Splice(first, last, 0);
          IF op = ORD("c") THEN Insert ELSE states[active].pos := NormalPosition(first) END
        ELSE message := "Yanked"
        END
      END
    ELSE VT.Bell
    END
  END Operate;

  PROCEDURE Paste(after: BOOLEAN);
    VAR p, n, prefix, suffix: INTEGER;
  BEGIN
    IF yankSize > 0 THEN
      p := states[active].pos; n := states[active].len; prefix := 0; suffix := 0;
      IF yankLine THEN
        IF after THEN
          p := NextLine(p);
          IF (p = n) & (n > 0) & ~Break(At(n-1)) THEN prefix := eolSize END
        ELSE p := LineStart(p)
        END;
        IF (p < n) & ~Break(CHR(yank.bytes[yankSize-1])) THEN suffix := eolSize END
      ELSIF after THEN p := Min(p+1, LineEnd(p))
      END;
      IF n + prefix + yankSize + suffix <= capacity THEN
        Splice(p, p, prefix+yankSize+suffix); redrawTail := TRUE;
        IF prefix > 0 THEN PutBreak(p); INC(p, prefix) END;
        Copy(buffers[active], yank, p, 0, yankSize);
        IF suffix > 0 THEN PutBreak(p+yankSize) END;
        states[active].pos := NormalPosition(p)
      ELSE message := "Buffer full"; VT.Bell
      END
    END
  END Paste;

  PROCEDURE ReadInto(name: Dir.Name; above: BOOLEAN);
    VAR len, p, n, prefix, suffix, other: INTEGER;
  BEGIN
    IF ReadFile(name, len, FALSE) & (len > 0) THEN
      p := states[active].pos; n := states[active].len; other := 1-active;
      prefix := 0; suffix := 0;
      IF above THEN p := LineStart(p)
      ELSE
        p := NextLine(p);
        IF (p = n) & (n > 0) & ~Break(At(n-1)) THEN prefix := eolSize END
      END;
      IF (p < n) & ~Break(CHR(buffers[other].bytes[len-1])) THEN suffix := eolSize END;
      IF n + prefix + len + suffix <= capacity THEN
        Copy(buffers[other], buffers[other], p+prefix, 0, len);
        Copy(buffers[other], buffers[active], 0, 0, p);
        Copy(buffers[other], buffers[active], p+prefix+len+suffix, p, n-p);
        active := other; INC(serial); states[active].version := serial;
        states[active].len := n+prefix+len+suffix;
        IF prefix > 0 THEN PutBreak(p); INC(p, prefix) END;
        IF suffix > 0 THEN PutBreak(p+len) END;
        states[active].pos := NormalPosition(p);
        undo := TRUE; mark := -1; previous := -1; Redraw; message := "Read"
      ELSE message := "Buffer full"
      END
    END
  END ReadInto;

  PROCEDURE WriteRange(text: ARRAY OF CHAR; VAR p, first, last: INTEGER): BOOLEAN;
    (*Only motions whose entire address fit on the prompt line are accepted.*)
    VAR count, at, target: INTEGER; key: CHAR; whole, ok: BOOLEAN;
  BEGIN
    count := 0;
    WHILE (text[p] >= "0") & (text[p] <= "9") DO
      count := Min(capacity, count*10 + ORD(text[p]) - ORD("0")); INC(p)
    END;
    key := text[p];
    ok := (key = "g") OR (key = "j") OR (key = "k") OR (key = "-") OR
          (key = "H") OR (key = "L") OR (key = "M") OR (key = 27X) OR (key = "`");
    IF ok THEN
      INC(p); at := states[active].pos; target := at;
      ok := ((text[p] = 0X) OR (text[p] = " ")) & Motion(ORD(key), count, 0, target, whole);
      IF ok THEN first := LineStart(Min(at, target)); last := NextLine(Max(at, target)) END
    END
    RETURN ok
  END WriteRange;

  PROCEDURE Colon;
    VAR text: ARRAY Width OF CHAR; name: Dir.Name; p, end, i, first, last: INTEGER;
      ok: BOOLEAN;
  BEGIN
    IF Prompt(":", text) THEN
      IF text = "q" THEN quit := Discard()
      ELSIF text = "q!" THEN quit := TRUE
      ELSIF text = "wq" THEN quit := SaveAll()
      ELSIF text[0] # 0X THEN
        p := 1; first := 0; last := states[active].len; ok := TRUE;
        IF (text[0] = "w") & (text[p] # 0X) & (text[p] # " ") THEN
          ok := WriteRange(text, p, first, last)
        END;
        WHILE text[p] = " " DO INC(p) END;
        end := p;
        WHILE text[end] # 0X DO INC(end) END;
        WHILE (end > p) & (text[end-1] = " ") DO DEC(end) END;
        IF ~ok THEN message := "Invalid write address"
        ELSIF end-p >= LEN(name) THEN message := "Filename too long"
        ELSE
          IF end = p THEN name := filename
          ELSE
            FOR i := 0 TO end-p-1 DO name[i] := text[p+i] END;
            name[end-p] := 0X
          END;
          IF text[0] = "e" THEN
            IF Discard() & Open(name) THEN VT.Clear END
          ELSIF (text[0] = "r") OR (text[0] = "R") THEN ReadInto(name, text[0] = "R")
          ELSIF text[0] = "w" THEN ok := Save(name, first, last)
          ELSE message := "Unknown : command"; VT.Bell
          END
        END
      END
    END
  END Colon;

  PROCEDURE Reflow(width: INTEGER);
    VAR n, first, limit, p, q, dest, col, spaces, other: INTEGER; ok: BOOLEAN;
  BEGIN
    IF mark < 0 THEN message := "Set a mark with m"
    ELSE
      IF width = 0 THEN width := 78 END;
      p := states[active].pos; first := LineStart(Min(p, mark)); limit := LineEnd(Max(p, mark));
      n := states[active].len; other := 1-active;
      p := first; dest := first; col := 0; ok := TRUE; undo := FALSE;
      WHILE ok & (p < limit) DO
        WHILE (p < limit) & White(At(p)) DO INC(p); Checkpoint(p) END;
        q := p;
        WHILE (q < limit) & ~White(At(q)) DO INC(q); Checkpoint(q) END;
        IF q > p THEN
          spaces := 0;
          IF col > 0 THEN
            IF col+1+q-p <= width THEN spaces := 1 ELSE spaces := eolSize; col := -1 END
          END;
          ok := dest+spaces+q-p+n-limit <= capacity;
          IF ok THEN
            IF col < 0 THEN
              buffers[other].bytes[dest] := eol[0];
              IF eolSize = 2 THEN buffers[other].bytes[dest+1] := eol[1] END;
              col := 0
            ELSIF spaces = 1 THEN
              buffers[other].bytes[dest] := ORD(" "); INC(col)
            END;
            INC(dest, spaces); INC(col, q-p);
            Copy(buffers[other], buffers[active], dest, p, q-p);
            INC(dest, q-p); p := q
          END
        END
      END;
      IF ok THEN
        Copy(buffers[other], buffers[active], 0, 0, first);
        Copy(buffers[other], buffers[active], dest, limit, n-limit);
        active := other; INC(serial); states[active].version := serial;
        states[active].len := dest+n-limit; states[active].pos := NormalPosition(first);
        undo := TRUE; mark := -1; previous := -1; Redraw
      ELSE message := "Buffer full"
      END
    END
  END Reflow;

  PROCEDURE Join;
    VAR p, q, end: INTEGER;
  BEGIN
    p := LineEnd(states[active].pos); q := NextLine(p);
    IF q < states[active].len THEN
      end := LineEnd(q);
      WHILE (q < end) & White(At(q)) DO INC(q); Checkpoint(q) END;
      Splice(p, q, 1); buffers[active].bytes[p] := ORD(" ")
    ELSE VT.Bell
    END
  END Join;

  PROCEDURE Number(VAR key: INTEGER): INTEGER;
    VAR count: INTEGER;
  BEGIN
    count := 0;
    WHILE (key >= ORD("0")) & (key <= ORD("9")) &
          ((key # ORD("0")) OR (count > 0)) DO
      count := Min(capacity, count*10 + key - ORD("0")); key := Key()
    END
    RETURN count
  END Number;

  PROCEDURE Command(key: INTEGER);
    VAR count, n, p, q, op, i, end: INTEGER; whole: BOOLEAN;
  BEGIN
    count := Number(key); p := states[active].pos;
    IF key = ORD("i") THEN Insert
    ELSIF (key = ORD("a")) OR (key = ORD("A")) THEN
      q := LineEnd(p);
      IF key = ORD("a") THEN q := Min(p+1, q) END;
      states[active].pos := q; Insert
    ELSIF (key = ORD("o")) OR (key = ORD("O")) THEN
      q := LineStart(p);
      IF key = ORD("o") THEN q := LineEnd(p) END;
      IF InsertBreak(q) THEN
        IF key = ORD("o") THEN INC(states[active].pos, eolSize) END;
        Insert
      END
    ELSIF (key = ORD("d")) OR (key = ORD("c")) OR (key = ORD("y")) THEN
      op := key; key := Key(); n := Number(key);
      IF key # VT.Escape THEN
        count := Max(1, count); n := Max(1, n);
        IF count > capacity DIV n THEN count := capacity ELSE count := count*n END;
        Operate(op, key, count)
      END
    ELSIF (key = ORD("D")) OR (key = ORD("C")) THEN
      op := ORD("d"); IF key = ORD("C") THEN op := ORD("c") END;
      Operate(op, ORD("$"), Max(1, count))
    ELSIF (key = ORD("x")) OR (key = ORD("s")) OR (key = VT.Delete) THEN
      op := ORD("d"); IF key = ORD("s") THEN op := ORD("c") END;
      Operate(op, ORD(" "), Max(1, count))
    ELSIF (key = ORD("r")) THEN
      key := Key(); end := Min(LineEnd(p), p+Max(1, count));
      IF ((key = 9) OR ((key >= 32) & (key <= 126))) & (end > p) THEN
        BeginChange(p);
        FOR i := p TO end-1 DO buffers[active].bytes[i] := key; Checkpoint(i) END
      END
    ELSIF (key = ORD("J")) THEN Join
    ELSIF (key = ORD("p")) OR (key = ORD("P")) THEN Paste(key = ORD("p"))
    ELSIF (key = ORD("u")) THEN
      IF undo THEN
        active := 1-active; Redraw; previous := -1; mark := -1;
        states[active].pos := NormalPosition(states[active].pos)
      ELSE message := "Nothing to undo"
      END
    ELSIF key = ORD("m") THEN mark := p
    ELSIF key = ORD("#") THEN Reflow(count)
    ELSIF (key = ORD(":")) THEN Colon
    ELSIF (key = ORD("q")) THEN quit := Discard()
    ELSIF (key = ORD("Z")) THEN
      IF Key() = ORD("Z") THEN
        IF states[active].version = saved THEN quit := TRUE
        ELSE quit := SaveAll()
        END
      ELSE VT.Bell
      END
    ELSIF key = 12 THEN Redraw
    ELSIF (key = VT.Escape) OR (key = 10) THEN
    ELSE
      IF Motion(key, count, 0, p, whole) THEN
        IF whole THEN
          end := LineEnd(p);
          WHILE (p < end) & White(At(p)) DO INC(p) END
        END;
        q := NormalPosition(p);
        IF q # states[active].pos THEN previous := states[active].pos; states[active].pos := q END
      ELSE VT.Bell
      END
    END
  END Command;

  PROCEDURE Repeat;
  BEGIN
    IF repeatCount > 0 THEN replaying := TRUE; replay := 0; Command(Key()); replaying := FALSE
    ELSE message := "Nothing to repeat"
    END
  END Repeat;

  PROCEDURE RepeatMatches;
    VAR p, start, limit, q, done, before: INTEGER; forward, more: BOOLEAN;
  BEGIN
    IF (repeatCount = 0) OR (pattern[0] = 0X) THEN message := "Set a search and make an edit first"
    ELSE
      start := states[active].pos; p := start;
      forward := searchDir > 0; done := 0; more := TRUE;
      IF mark < 0 THEN
        IF forward THEN limit := states[active].len ELSE limit := 0 END
      ELSIF forward THEN limit := LineEnd(mark)
      ELSE limit := LineStart(mark)
      END;
      WHILE more & (done < 50) DO
        q := FindText(p, 1);
        IF forward THEN more := (q > p) & (q < limit)
        ELSE more := (q < p) & (q >= limit)
        END;
        IF more THEN
          states[active].pos := q; before := states[active].len;
          replaying := TRUE; replay := 0; Command(Key()); replaying := FALSE;
          INC(done); p := states[active].pos;
          IF forward THEN
            IF (mark < 0) THEN limit := states[active].len ELSE limit := LineEnd(mark) END;
            IF states[active].len < before THEN
              (*A deletion can expose the next match at the same byte.*)
              p := Min(p, q)-1
            ELSE p := Max(p, q)
            END
          ELSE p := Min(p, q)
          END;
          IF COberon.CurTask # NIL THEN COberon.Pause END
        END
      END;
      states[active].pos := NormalPosition(Min(start, states[active].len));
      IF done = 0 THEN message := "No matching edits"
      ELSIF done = 50 THEN message := "50 matches edited"
      ELSE message := "Matches edited"
      END
    END
  END RepeatMatches;

  PROCEDURE Edit*;
    VAR name: Dir.Name; i, key: INTEGER;
  BEGIN
    IF session THEN Out.String("Editor busy"); Out.Ln
    ELSIF ~Shell.GetArgument(name) OR ~Dir.NameOK(name) THEN
      Out.String("Usage: Edit <filename>"); Out.Ln
    ELSE
      session := TRUE; message := "";
      IF Open(name) THEN
        quit := FALSE; editing := FALSE; info := FALSE; afterCR := FALSE; yankSize := 0;
        replaying := FALSE; pattern := ""; searchDir := 1; findDir := 0;
        VT.Wrap(FALSE); VT.Clear;
        REPEAT
          Draw; message := ""; info := FALSE; changed := FALSE; keyCount := 0;
          key := Key();
          IF key = ORD("?") THEN info := TRUE
          ELSIF key = ORD(".") THEN Repeat
          ELSIF key = ORD("*") THEN RepeatMatches
          ELSE
            Command(key);
            IF changed THEN
              repeatCount := 0;
              IF keyCount <= LEN(repeatKeys) THEN
                repeatCount := keyCount;
                FOR i := 0 TO repeatCount-1 DO repeatKeys[i] := keys[i] END
              END
            END
          END
        UNTIL quit;
        VT.Reverse(FALSE); VT.Wrap(TRUE); VT.Clear; Out.Ln
      ELSE Out.String(message); Out.Ln
      END;
      session := FALSE
    END
  END Edit;

BEGIN active := 0; serial := 0; session := FALSE; UseDefault
END SEditor.
