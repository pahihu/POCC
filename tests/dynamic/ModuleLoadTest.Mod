MODULE ModuleLoadTest;
  IMPORT MainDebug, Modules, Storage, D := FlatDrive, DynamicHost, WatchDog, UART, Out, SYSTEM;
  VAR top, end, count: INTEGER; m, head, dep: Modules.Module; run: Modules.Command;
    id: Modules.ModuleName;
BEGIN
  WatchDog.Disable; Out.Init(UART.PutCh);
  IF SYSTEM.BIT(-60, 0) THEN Storage.ReserveBelowStack(4096) END;
  head := Modules.root; end := Modules.AllocPtr; count := DynamicHost.count;
  Modules.Load("ModuleLoadTest", m); ASSERT((m = head) & (Modules.res = Modules.OK));
  Modules.Load("Missing", m); ASSERT((m = NIL) & (Modules.res = Modules.NoFile));
  Modules.Load("BadImport", m); ASSERT((m = NIL) & (Modules.res = Modules.BadKey));
  ASSERT((Modules.importing = "BadImport") & (Modules.imported = "DynamicDep"));
  Modules.Load("Cycle", m); ASSERT((m = NIL) & (Modules.res = Modules.ImportCycle));
  Modules.Load("Broken", m); ASSERT((m = NIL) & (Modules.res = Modules.BadObject));
  Modules.Load("TooBig", m); ASSERT((m = NIL) & (Modules.res = Modules.NoSpace));
  ASSERT((Modules.root = head) & (Modules.AllocPtr = end));
  ASSERT((DynamicHost.count = count) & (Modules.Find("DynamicDep") = NIL));
  Modules.Load("DynamicApp", m); ASSERT((m # NIL) & (Modules.res = Modules.OK));
  SYSTEM.GET(20, top); ASSERT(top = SYSTEM.VAL(INTEGER, m));
  ASSERT((m = Modules.root) & (m.num = head.num + 2));
  dep := Modules.Find("DynamicDep");
  ASSERT((dep # NIL) & (dep.num = head.num + 1) & (dep.refcnt = 1));
  ASSERT((DynamicHost.count = 3) & (Modules.AllocPtr > end));
  id := "Check"; run := Modules.FindCommand(m, id); ASSERT(run # NIL); run;
  ASSERT(DynamicHost.count = 7);
  Modules.Load("DynamicApp", m); ASSERT((m = Modules.root) & (DynamicHost.count = 7));
  D.Unmount(); ASSERT(D.res = D.OK);
  Out.String("ModuleLoadTest PASS"); Out.Ln
END ModuleLoadTest.
