MODULE DynamicConsole;
  IMPORT MainDebug, Oberon := COberon, Input, Out, RS232, Shell, Storage, Modules;

  VAR shellStack: ARRAY 6144 OF BYTE;
    shellDesc: Oberon.TaskDesc;

  PROCEDURE Load(name: ARRAY OF CHAR);
    VAR m: Modules.Module;
  BEGIN
    Modules.Load(name, m);
    IF m # NIL THEN Out.String(m.name); Out.Ln
    ELSE
      Out.String("Load failed "); Out.Int(Modules.res, 0);
      Out.Char(" "); Out.String(Modules.importing);
      IF Modules.imported[0] # 0X THEN Out.Char(" "); Out.String(Modules.imported) END;
      Out.Ln
    END
  END Load;

BEGIN
  Storage.SetStackReserve(4000H);
  Storage.ReserveBelowStack(1024 * 1024);
  Shell.SetLoader(Load);
  Input.Init(RS232.GetCh, RS232.Available);
  Out.Init(RS232.PutCh);
  Oberon.InstallLo(Oberon.NewTask(shellDesc, Shell.Run, 0, 0), shellStack);
  Oberon.Loop
END DynamicConsole.
