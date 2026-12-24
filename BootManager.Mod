MODULE BootManager;
  IMPORT Main, MainDebug, O := COberon, TCPNet, BootSlots, BootUpdate;

  CONST AppName = "Application.bin"; SSID = ""; WiFiPassword = "";
    UpdateWindow = 8000;

  VAR descriptor: O.TaskDesc; stack: ARRAY 4096 OF BYTE;

  PROCEDURE Run;
    VAR status: INTEGER;
  BEGIN
    BootSlots.SetCheckpoint(O.Pause);
    status := TCPNet.Init(5000);
    IF (status = TCPNet.OK) & (SSID # "") THEN status := TCPNet.Join(SSID,WiFiPassword,15000) END;
    IF status = TCPNet.OK THEN BootUpdate.Window(BootUpdate.Port,UpdateWindow,AppName) END;
    BootSlots.StartApplication(AppName);
    (*A bad permanent application leaves a recovery listener on the boot image.*)
    IF TCPNet.Status() = TCPNet.OK THEN BootUpdate.Window(BootUpdate.Port,0,AppName) END;
    Main.Abort
  END Run;

BEGIN O.InstallLo(O.NewTask(descriptor,Run,0,0),stack); O.Loop
END BootManager.
