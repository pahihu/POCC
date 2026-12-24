MODULE HTTPDevice;
  IMPORT Main, O := COberon, FlatDrive, TCPNet, HTTP, DBFWeb;

  CONST Port = 80; SSID = ""; WiFiPassword = "";
  VAR descriptor: O.TaskDesc; stack: ARRAY 2048 OF BYTE;

  PROCEDURE Run;
    VAR status: INTEGER;
  BEGIN
    FlatDrive.Mount;
    IF ~DBFWeb.Register() THEN Main.Abort END;
    status := TCPNet.Init(5000);
    IF (status = TCPNet.OK) & (SSID # "") THEN
      status := TCPNet.Join(SSID, WiFiPassword, 15000)
    END;
    IF status = TCPNet.OK THEN status := HTTP.Run(Port) END;
    Main.Abort
  END Run;

BEGIN
  O.InstallLo(O.NewTask(descriptor, Run, 0, 0), stack); O.Loop
END HTTPDevice.
