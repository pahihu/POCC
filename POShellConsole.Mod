MODULE POShellConsole;
  IMPORT MainDebug, Oberon := COberon, Input, RS232, POShell;

  VAR shellStack: ARRAY 1536 * Oberon.StackScale OF BYTE;
    shellDesc: Oberon.TaskDesc;

BEGIN
  Input.Init(RS232.GetCh, RS232.Available);
  POShell.Init(RS232.PutCh);
  Oberon.InstallLo(Oberon.NewTask(shellDesc, POShell.Run, 0, 0), shellStack);
  Oberon.Loop
END POShellConsole.
