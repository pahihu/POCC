MODULE DynamicConsole;
  IMPORT Main, MainDebug, Oberon := COberon, Input, Out, RS232, Shell, Storage, Modules, Dir := FlatDir;

  VAR shellStack: ARRAY 6144 * Oberon.StackScale OF BYTE;
    shellDesc: Oberon.TaskDesc;

  PROCEDURE LoadModule(name: ARRAY OF CHAR);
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
  END LoadModule;

  PROCEDURE ShowModules*;
  BEGIN Shell.ShowModules
  END ShowModules;

  PROCEDURE ShowCommands*;
  BEGIN Shell.ShowCommands
  END ShowCommands;

  PROCEDURE Load*;
  BEGIN Shell.Load
  END Load;

  PROCEDURE Edit*;
    VAR m: Modules.Module; command: Modules.Command;
      name: Modules.ModuleName; path: Dir.Name;
  BEGIN
    IF Shell.GetArgument(path) & Dir.NameOK(path) THEN
      Modules.Load("SEditor", m);
      IF m # NIL THEN
        name := "Edit"; command := Modules.FindCommand(m, name);
        IF command # NIL THEN command
        ELSE Out.String("SEditor.Edit is unavailable"); Out.Ln
        END
      ELSE
        Out.String("Cannot load SEditor: "); Out.Int(Modules.res, 0); Out.Char(" ");
        Out.String(Modules.importing); Out.Char(" "); Out.String(Modules.imported); Out.Ln
      END
    ELSE Out.String("Usage: Edit <filename>"); Out.Ln
    END
  END Edit;

  PROCEDURE Run;
  BEGIN Shell.RunWithArguments("DynamicConsole")
  END Run;

BEGIN
  IF Main.MemLim <= 112 * 1024 THEN
    (*The loader has a separate coroutine stack. Leave room for editor code
      and buffers in the module arena, and for staged file descriptors.*)
    Storage.SetStackReserve(4096); Storage.ReserveBelowStack(3840)
  ELSE
    Storage.SetStackReserve(4000H); Storage.ReserveBelowStack(1024 * 1024)
  END;
  Shell.SetLoader(LoadModule);
  Input.Init(RS232.GetCh, RS232.Available);
  Out.Init(RS232.PutCh);
  Oberon.InstallLo(Oberon.NewTask(shellDesc, Run, 0, 0), shellStack);
  Oberon.Loop
END DynamicConsole.
