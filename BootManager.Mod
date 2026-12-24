MODULE BootManager;
  IMPORT Main, MainDebug, O := COberon, TCPNet, BootSlots, BootUpdate, Storage, Modules;

  CONST AppName = "Application.bin"; SSID = ""; WiFiPassword = "";
    UpdateWindow = 8000;

  VAR descriptor: O.TaskDesc; stack: ARRAY 6144 * O.StackScale OF BYTE;

  PROCEDURE StartApplication(name: ARRAY OF CHAR): BOOLEAN;
    VAR n, i: INTEGER; id: Modules.ModuleName; m: Modules.Module;
  BEGIN
    n := 0;
    WHILE (n < LEN(name)) & (name[n] # 0X) DO INC(n) END;
    m := NIL;
    IF (n >= 4) & (name[n-4] = ".") & (name[n-3] = "r") &
        (name[n-2] = "s") & (name[n-1] = "c") THEN
      DEC(n, 4);
      IF (n > 0) & (n < LEN(id)) THEN
        FOR i := 0 TO n-1 DO id[i] := name[i] END;
        id[n] := 0X;
        Storage.ReserveBelowStack(1024 * 1024);
        Modules.Load(id, m)
      END;
      IF (m = NIL) & BootSlots.Read() & (BootSlots.state.phase = BootSlots.Attempted) THEN
        BootSlots.Reboot
      END
    ELSE BootSlots.StartApplication(name)
    END
    RETURN m # NIL
  END StartApplication;

  PROCEDURE Run;
    VAR status: INTEGER;
  BEGIN
    BootSlots.SetCheckpoint(O.Pause);
    status := TCPNet.Init(5000);
    IF (status = TCPNet.OK) & (SSID # "") THEN status := TCPNet.Join(SSID,WiFiPassword,15000) END;
    IF status = TCPNet.OK THEN BootUpdate.Window(BootUpdate.Port,UpdateWindow,AppName) END;
    IF StartApplication(AppName) THEN
      (*The module body has run. Leave the scheduler serving its tasks.*)
      O.Remove(O.CurTask); O.Pause
    ELSE
      (*A bad permanent application leaves a recovery listener on the boot image.*)
      IF TCPNet.Status() = TCPNet.OK THEN BootUpdate.Window(BootUpdate.Port,0,AppName) END;
      Main.Abort
    END
  END Run;

BEGIN
  Storage.SetStackReserve(4096);
  O.InstallLo(O.NewTask(descriptor,Run,0,0),stack); O.Loop
END BootManager.
