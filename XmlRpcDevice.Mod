MODULE XmlRpcDevice;
  IMPORT Main, O := COberon, FlatDrive, TCPNet, HTTP, HTTPXmlRpc, Modules, Storage;

  CONST Port = 80; SSID = ""; WiFiPassword = "";
  VAR descriptor: O.TaskDesc; stack: ARRAY 2048 * O.StackScale OF BYTE;

  PROCEDURE Load(name: ARRAY OF CHAR; VAR module: Modules.Module);
  BEGIN Modules.Load(name, module)
  END Load;

  PROCEDURE Run;
    VAR status: INTEGER;
  BEGIN
    FlatDrive.Mount; IF ~FlatDrive.mounted THEN Main.Abort END;
    HTTP.SetCommands(FALSE);
    IF ~HTTPXmlRpc.Init(Load) OR ~HTTPXmlRpc.Allow("examples", "RpcEcho") THEN Main.Abort END;
    status := TCPNet.Init(5000);
    IF (status = TCPNet.OK) & (SSID # "") THEN
      status := TCPNet.Join(SSID, WiFiPassword, 15000)
    END;
    IF status = TCPNet.OK THEN status := HTTP.Run(Port) END;
    Main.Abort
  END Run;

BEGIN
  Storage.SetStackReserve(4096);
  O.InstallLo(O.NewTask(descriptor, Run, 0, 0), stack); O.Loop
END XmlRpcDevice.
