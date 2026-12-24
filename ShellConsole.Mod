MODULE ShellConsole;
  IMPORT MainDebug, Oberon := COberon, Input, Out, RS232, Shell;

BEGIN
  Input.Init(RS232.GetCh, RS232.Available);
  Out.Init(RS232.PutCh);
  Oberon.InstallLo(Oberon.NewTask(Shell.Run, 0, 0));
  Oberon.Loop
END ShellConsole.
