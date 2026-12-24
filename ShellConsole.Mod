MODULE ShellConsole;
  IMPORT MainDebug, Oberon := COberon, Input, Out, RS232, Shell;

  VAR shellStack: ARRAY 256 * Oberon.StackScale OF BYTE;
    shellDesc: Oberon.TaskDesc;

BEGIN
  Input.Init(RS232.GetCh, RS232.Available);
  Out.Init(RS232.PutCh);
  Oberon.InstallLo(Oberon.NewTask(shellDesc, Shell.Run, 0, 0), shellStack);
  Oberon.Loop
END ShellConsole.
