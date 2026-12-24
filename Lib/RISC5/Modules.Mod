MODULE Modules;
  IMPORT SYSTEM, Main, Storage, D := FlatDrive, Dir := FlatDir, ModuleInfo;

  CONST
    OK* = 0; BadName* = 1; NoFile* = 2; BadKey* = 3; BadVersion* = 4;
    BadObject* = 5; ImportCycle* = 6; NoSpace* = 7; Busy* = 8;
    DescSize = 80; MaxModules = 55; MaxImports = 16; MaxDepth = 16;
    MT = 12; Table = 32; ImageEnd = 16; RootAdr = 20;

  TYPE
    Module* = ModuleInfo.Module;
    Command* = ModuleInfo.Command;
    ModuleName* = ModuleInfo.ModuleName;
    ModDesc* = ModuleInfo.ModDesc;

  VAR root*: Module;
    AllocPtr*, res*: INTEGER;
    importing*, imported*: ModuleName;
    staged: Module;
    tail, limit: INTEGER;
    loading: ARRAY MaxDepth OF ModuleName;
    busy: BOOLEAN;

  PROCEDURE Find*(name: ARRAY OF CHAR): Module;
  BEGIN RETURN ModuleInfo.Find(name)
  END Find;

  PROCEDURE NextCommand*(m: Module; VAR pos: INTEGER; VAR name: ModuleName): Command;
  BEGIN RETURN ModuleInfo.NextCommand(m, pos, name)
  END NextCommand;

  PROCEDURE FindCommand*(m: Module; wanted: ModuleName): Command;
  BEGIN RETURN ModuleInfo.FindCommand(m, wanted)
  END FindCommand;

  PROCEDURE Fail(code: INTEGER);
  BEGIN IF res = OK THEN res := code END
  END Fail;

  PROCEDURE ReadInt(VAR r: Dir.File): INTEGER;
    VAR b: ARRAY 4 OF BYTE; x: INTEGER;
  BEGIN
    x := 0;
    IF res = OK THEN
      IF (Dir.Read(r, b, 4) = 4) & (D.res = D.OK) THEN x := D.Get32(b, 0)
      ELSE Fail(BadObject)
      END
    END
    RETURN x
  END ReadInt;

  PROCEDURE ReadChar(VAR r: Dir.File): CHAR;
    VAR b: ARRAY 1 OF BYTE; ch: CHAR;
  BEGIN
    ch := 0X;
    IF res = OK THEN
      IF (Dir.Read(r, b, 1) = 1) & (D.res = D.OK) THEN ch := CHR(b[0])
      ELSE Fail(BadObject)
      END
    END
    RETURN ch
  END ReadChar;

  PROCEDURE ReadName(VAR r: Dir.File; VAR name: ModuleName);
    VAR n: INTEGER; ch: CHAR;
  BEGIN
    CLEAR(name); n := 0; ch := ReadChar(r);
    WHILE (res = OK) & (ch # 0X) & (n < LEN(name) - 1) DO
      name[n] := ch; INC(n); ch := ReadChar(r)
    END;
    name[n] := 0X;
    IF ch # 0X THEN Fail(BadObject) END
  END ReadName;

  PROCEDURE NameLength(name: ARRAY OF CHAR): INTEGER;
    VAR n: INTEGER; ch: CHAR; valid: BOOLEAN;
  BEGIN
    n := 0; valid := TRUE;
    WHILE valid & (n < LEN(name)) & (n < 32) & (name[n] # 0X) DO
      ch := name[n];
      IF (ch >= "A") & (ch <= "Z") OR (ch >= "a") & (ch <= "z") OR
          (n > 0) & (((ch >= "0") & (ch <= "9")) OR (ch = "_")) THEN INC(n)
      ELSE valid := FALSE
      END
    END;
    IF ~valid THEN n := -1 END
    RETURN n
  END NameLength;

  PROCEDURE PutWord(VAR p: INTEGER; end, value: INTEGER);
  BEGIN
    IF p <= end - 4 THEN SYSTEM.PUT(p, value); INC(p, 4)
    ELSE Fail(BadObject)
    END
  END PutWord;

  PROCEDURE ReadWords(VAR r: Dir.File; VAR p: INTEGER; end, count: INTEGER);
    VAR x: INTEGER;
  BEGIN
    IF (count < 0) OR (count > (end - p) DIV 4) THEN Fail(BadObject)
    ELSE
      WHILE (res = OK) & (count > 0) DO
        x := ReadInt(r); SYSTEM.PUT(p, x); INC(p, 4); DEC(count)
      END
    END
  END ReadWords;

  PROCEDURE CodeOffset(m: Module; x: INTEGER): BOOLEAN;
  BEGIN RETURN (x >= 0) & (x MOD 4 = 0) & (x < m.imp - m.code)
  END CodeOffset;

  PROCEDURE Entry(m: Module; index: INTEGER): INTEGER;
    VAR x: INTEGER;
  BEGIN
    x := 0;
    IF index < (m.ptr - m.ent) DIV 4 THEN SYSTEM.GET(m.ent + index * 4, x)
    ELSE Fail(BadObject)
    END
    RETURN x
  END Entry;

  PROCEDURE Relocate(m: Module; fix, kind, types: INTEGER);
    (*The RSC encodes backwards chains for calls, static bases and types.*)
    VAR base, words, adr, inst, disp, mno, index, offset, dest: INTEGER; imp: Module;
  BEGIN
    base := m.code; words := (m.imp - base) DIV 4;
    IF kind = 2 THEN base := m.data; words := types DIV 4 END;
    WHILE (fix # 0) & (res = OK) DO
      IF (fix < 0) OR (fix >= words) THEN Fail(BadObject)
      ELSE
        adr := base + fix * 4; SYSTEM.GET(adr, inst);
        disp := inst MOD 1000H; mno := inst DIV 100000H MOD 10H; imp := NIL;
        IF kind = 2 THEN mno := inst DIV 1000000H MOD 10H END;
        IF (disp = 0) OR (disp > fix) OR (mno > (m.cmd - m.imp) DIV 4) THEN Fail(BadObject)
        ELSE
          IF mno # 0 THEN SYSTEM.GET(m.imp + (mno - 1) * 4, imp) END;
          IF kind = 0 THEN
            IF imp = NIL THEN Fail(BadObject)
            ELSE
              offset := Entry(imp, inst DIV 1000H MOD 100H);
              IF CodeOffset(imp, offset) THEN
                dest := (imp.code + offset - adr - 4) DIV 4;
                SYSTEM.PUT(adr, 0F7000000H + dest MOD 1000000H)
              ELSE Fail(BadObject)
              END
            END
          ELSIF kind = 1 THEN
            index := m.num;
            IF imp # NIL THEN
              index := imp.num;
              IF fix + 1 >= words THEN Fail(BadObject)
              ELSE
                SYSTEM.GET(adr + 4, dest); offset := Entry(imp, dest MOD 100H);
                IF ODD(dest DIV 100H) THEN INC(offset, imp.code - imp.data) END;
                IF (offset < 0) OR (offset >= 10000H) THEN Fail(BadObject)
                ELSE SYSTEM.PUT(adr + 4, dest DIV 10000H * 10000H + offset)
                END
              END
            END;
            SYSTEM.PUT(adr, (inst DIV 1000000H * 10H + MT) * 100000H + index * 4)
          ELSE
            offset := inst DIV 1000H MOD 1000H;
            IF imp # NIL THEN offset := Entry(imp, offset) ELSE imp := m END;
            IF (offset < 0) OR (offset MOD 4 # 0) OR (offset >= imp.code - imp.data) THEN Fail(BadObject)
            ELSE SYSTEM.PUT(adr, imp.data + offset)
            END
          END;
          DEC(fix, disp)
        END
      END
    END
  END Relocate;

  PROCEDURE ReadBody(VAR r: Dir.File; m: Module; VAR deps: ARRAY OF Module; count: INTEGER);
    VAR p, end, n, i, types, dataEnd, at, a, b, c, body: INTEGER;
      ch: CHAR; name: ModuleName;
  BEGIN
    p := m.data; end := SYSTEM.VAL(INTEGER, m) + m.size;
    types := ReadInt(r);
    IF types MOD 4 # 0 THEN Fail(BadObject) END;
    ReadWords(r, p, end, types DIV 4);
    n := ReadInt(r);
    IF (n < 0) OR (n MOD 4 # 0) OR (n > end - p) THEN Fail(BadObject)
    ELSE WHILE n > 0 DO PutWord(p, end, 0); DEC(n, 4) END
    END;
    dataEnd := p;
    n := ReadInt(r);
    IF (n < 0) OR (n MOD 4 # 0) OR (n > end - p) THEN Fail(BadObject)
    ELSE
      WHILE (n > 0) & (res = OK) DO ch := ReadChar(r); SYSTEM.PUT(p, ch); INC(p); DEC(n) END
    END;
    SYSTEM.PUT(SYSTEM.ADR(m.code), p); n := ReadInt(r); ReadWords(r, p, end, n);
    SYSTEM.PUT(SYSTEM.ADR(m.imp), p);
    FOR i := 0 TO count - 1 DO PutWord(p, end, SYSTEM.VAL(INTEGER, deps[i])) END;
    SYSTEM.PUT(SYSTEM.ADR(m.cmd), p); ReadName(r, name);
    WHILE (res = OK) & (name[0] # 0X) DO
      n := NameLength(name); at := p;
      IF n < 1 THEN Fail(BadObject)
      ELSE
        i := 0;
        WHILE i <= n DIV 4 DO PutWord(p, end, 0); INC(i) END;
        IF res = OK THEN
          FOR i := 0 TO n - 1 DO SYSTEM.PUT(at + i, name[i]) END;
          n := ReadInt(r);
          IF CodeOffset(m, n) THEN PutWord(p, end, n) ELSE Fail(BadObject) END
        END
      END;
      ReadName(r, name)
    END;
    PutWord(p, end, 0);
    SYSTEM.PUT(SYSTEM.ADR(m.ent), p); n := ReadInt(r); ReadWords(r, p, end, n);
    SYSTEM.PUT(SYSTEM.ADR(m.ptr), p); n := ReadInt(r);
    WHILE (res = OK) & (n >= 0) DO
      IF (n MOD 4 # 0) OR (n >= dataEnd - m.data) THEN Fail(BadObject)
      ELSE PutWord(p, end, m.data + n)
      END;
      n := ReadInt(r)
    END;
    PutWord(p, end, 0);
    a := ReadInt(r); b := ReadInt(r); c := ReadInt(r); body := ReadInt(r); ch := ReadChar(r);
    IF (n # -1) OR (p # end) OR (ch # "O") OR (r.pos # r.size) OR
        ~CodeOffset(m, body) OR (Entry(m, 0) # body) THEN Fail(BadObject)
    END;
    Relocate(m, a, 0, types); Relocate(m, b, 1, types); Relocate(m, c, 2, types)
  END ReadBody;

  PROCEDURE LoadOne(name: ModuleName; depth: INTEGER): Module;
    VAR m, dep: Module; r: Dir.File;
      deps: ARRAY MaxImports OF Module;
      filename: ARRAY 20 OF CHAR; fileNameID, depName: ModuleName;
      n, i, size, key, depKey, count: INTEGER;
      version: CHAR;
  BEGIN
    m := staged;
    WHILE (m # NIL) & (m.name # name) DO m := m.next END;
    IF m = NIL THEN
      importing := name; n := NameLength(name); i := 0; count := 0;
      IF (n < 1) OR (n > LEN(filename) - 5) THEN Fail(BadName)
      ELSIF depth = MaxDepth THEN Fail(NoSpace)
      ELSE
        WHILE (i < depth) & (loading[i] # name) DO INC(i) END;
        IF i < depth THEN Fail(ImportCycle) END
      END;
      IF res = OK THEN
        loading[depth] := name;
        FOR i := 0 TO n - 1 DO filename[i] := name[i] END;
        filename[n] := "."; filename[n + 1] := "r"; filename[n + 2] := "s";
        filename[n + 3] := "c"; filename[n + 4] := 0X;
        Dir.OpenExact(r, filename);
        IF D.res # D.OK THEN Fail(NoFile)
        ELSE
          ReadName(r, fileNameID); key := ReadInt(r);
          version := ReadChar(r); size := ReadInt(r);
          IF fileNameID # name THEN Fail(BadObject)
          ELSIF version # 1X THEN Fail(BadVersion)
          ELSIF (size <= 0) OR (size MOD 4 # 0) THEN Fail(BadObject)
          END;
          ReadName(r, depName);
          WHILE (res = OK) & (depName[0] # 0X) DO
            IF count = MaxImports THEN Fail(BadObject)
            ELSE
              depKey := ReadInt(r);
              IF res = OK THEN
                dep := LoadOne(depName, depth + 1);
                IF res = OK THEN
                  importing := name;
                  IF dep.key # depKey THEN imported := depName; Fail(BadKey)
                  ELSE deps[count] := dep; INC(count)
                  END
                END
              END;
              ReadName(r, depName)
            END
          END;
          IF res = OK THEN
            importing := name;
            IF (size > limit - tail - DescSize) OR (staged.num >= MaxModules) THEN Fail(NoSpace)
            ELSE
              m := SYSTEM.VAL(Module, tail);
              SYSTEM.COPY(SYSTEM.ADR(name), SYSTEM.ADR(m.name), LEN(name) DIV 4);
              SYSTEM.PUT(SYSTEM.ADR(m.next), staged); SYSTEM.PUT(SYSTEM.ADR(m.key), key);
              SYSTEM.PUT(SYSTEM.ADR(m.num), staged.num + 1);
              SYSTEM.PUT(SYSTEM.ADR(m.size), size + DescSize);
              SYSTEM.PUT(SYSTEM.ADR(m.refcnt), 0); SYSTEM.PUT(SYSTEM.ADR(m.unused), 0);
              SYSTEM.PUT(SYSTEM.ADR(m.data), tail + DescSize);
              ReadBody(r, m, deps, count);
              IF res = OK THEN staged := m; INC(tail, m.size) END
            END
          END;
          Dir.CloseReader(r)
        END
      END
    END;
    IF res # OK THEN m := NIL END
    RETURN m
  END LoadOne;

  PROCEDURE Load*(name: ARRAY OF CHAR; VAR newmod: Module);
    VAR id: ModuleName; m, dep: Module; n, i, p, at: INTEGER; body: Command;
  BEGIN
    newmod := NIL; importing[0] := 0X; imported[0] := 0X; n := NameLength(name);
    IF (n < 1) OR (n >= LEN(id)) OR (n >= LEN(name)) THEN res := BadName
    ELSE
      CLEAR(id); FOR i := 0 TO n - 1 DO id[i] := name[i] END;
      id[n] := 0X;
      IF busy THEN res := Busy
      ELSE
        res := OK; importing := id; newmod := Find(id);
        IF newmod = NIL THEN
          busy := TRUE; Main.EnterMemory; IF ~D.mounted THEN D.Mount END;
          tail := AllocPtr; staged := root; limit := Main.stackOrg - Storage.stackReserve;
          IF Storage.heapOrg < limit THEN limit := Storage.heapOrg END;
          m := LoadOne(id, 0);
          IF res = OK THEN
            (*Commit only after every dependency and relocation has checked out.
              The table gives initialization order without recursive calls.*)
            n := root.num + 1;
            WHILE m # root DO
              SYSTEM.PUT(Table + m.num * 4, m.data);
              p := m.imp;
              WHILE p < m.cmd DO
                SYSTEM.GET(p, dep);
                SYSTEM.PUT(SYSTEM.ADR(dep.refcnt), dep.refcnt + 1); INC(p, 4)
              END;
              m := m.next
            END;
            AllocPtr := tail;
            FOR i := n TO staged.num DO
              SYSTEM.GET(Table + i * 4, at);
              m := SYSTEM.VAL(Module, at - DescSize);
              (*Keep initializer globals visible to GC even if the body yields.
                Publish the module to Find and shell callers after initialization.*)
              SYSTEM.PUT(RootAdr, m);
              SYSTEM.GET(m.ent, at); body := SYSTEM.VAL(Command, m.code + at); body;
              root := m; ModuleInfo.Publish(m)
            END;
            newmod := root; res := OK; importing := id; imported[0] := 0X
          END;
          Main.LeaveMemory; busy := FALSE
        END
      END
    END
  END Load;

BEGIN
  ASSERT(SYSTEM.SIZE(ModDesc) = DescSize);
  SYSTEM.GET(RootAdr, root); SYSTEM.GET(ImageEnd, AllocPtr); busy := FALSE;
  res := OK; importing[0] := 0X; imported[0] := 0X
END Modules.
