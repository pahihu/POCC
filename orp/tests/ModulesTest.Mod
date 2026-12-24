MODULE ModulesTest;
  IMPORT Main, MainDebug, Out, UART, Modules, SYSTEM;
  VAR calls: INTEGER;

  PROCEDURE A*;
  BEGIN INC(calls) END A;

  PROCEDURE Four*;
  BEGIN INC(calls, 4) END Four;

  PROCEDURE WithArgs*(n: INTEGER);
  BEGIN INC(calls, n) END WithArgs;

  PROCEDURE Value*(): INTEGER;
  BEGIN RETURN calls END Value;

  PROCEDURE Hidden;
  BEGIN INC(calls, 100) END Hidden;

  PROCEDURE CheckCommands(m: Modules.Module);
    VAR p, n, offset, count: INTEGER; ch: CHAR;
      name: Modules.ModuleName; command: Modules.Command;
  BEGIN p := m.cmd; count := 0;
    SYSTEM.GET(p, ch);
    WHILE ch # 0X DO
      n := 0;
      REPEAT
        ASSERT(p < m.ent); ASSERT(n < LEN(name)-1);
        name[n] := ch; INC(n); INC(p); SYSTEM.GET(p, ch)
      UNTIL ch = 0X;
      name[n] := 0X;
      p := (p+4) DIV 4*4; ASSERT(p+4 <= m.ent);
      SYSTEM.GET(p, offset); INC(p, 4);
      ASSERT((offset >= 0) & (m.code+offset < m.imp));
      command := SYSTEM.VAL(Modules.Command, m.code+offset);
      IF name = "A" THEN ASSERT(command = A)
      ELSIF name = "Four" THEN ASSERT(command = Four)
      ELSE ASSERT(FALSE)
      END;
      command; INC(count); SYSTEM.GET(p, ch)
    END;
    ASSERT(count = 2); ASSERT(calls = 5); ASSERT(p+4 = m.ent)
  END CheckCommands;

  PROCEDURE Check;
    VAR m, found: Modules.Module; p, modules, previous: INTEGER; ch: CHAR;
  BEGIN ASSERT(SYSTEM.SIZE(Modules.ModDesc) = 80);
    SYSTEM.GET(20, p); ASSERT(p = SYSTEM.VAL(INTEGER, Modules.root));
    ASSERT(Modules.root # NIL); ASSERT(Modules.root.name = "ModulesTest");
    m := Modules.root; found := NIL; modules := 0; previous := m.num+1;
    WHILE m # NIL DO
      ASSERT(m.num = previous-1); previous := m.num; INC(modules);
      ASSERT(m.data = SYSTEM.VAL(INTEGER, m)+80);
      ASSERT((m.size >= 80) & (m.size MOD 4 = 0));
      ASSERT((m.data <= m.code) & (m.code < m.imp));
      ASSERT((m.imp <= m.cmd) & (m.cmd < m.ent) & (m.ent <= m.ptr));
      IF m.name = "ModulesTest" THEN found := m END;
      IF m.name = "Modules" THEN
        SYSTEM.GET(m.cmd, ch); ASSERT(ch = 0X) (*No parameterless exported procedures.*)
      END;
      m := m.next
    END;
    ASSERT(modules = Modules.root.num); ASSERT(previous = 1); ASSERT(found # NIL);
    CheckCommands(found)
  END Check;

BEGIN
  Out.Init(UART.PutCh); calls := 0; Check;
  Out.String("ModulesTest PASS"); Out.Ln; Main.Abort
END ModulesTest.
