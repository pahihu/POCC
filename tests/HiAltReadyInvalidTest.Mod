MODULE HiAltReadyInvalidTest;
  IMPORT MainDebug, O := COberon, Channels;
  VAR inputs: ARRAY 1 OF Channels.Channel;
    selected: Channels.Channel;
  PROCEDURE Send;
  BEGIN Channels.SendInt(inputs[0], 1) END Send;
  PROCEDURE Receive;
  BEGIN selected := Channels.AltReceive(inputs, 0) END Receive;
BEGIN
  Channels.Init(inputs[0]);
  O.InstallHi(O.NewTask(Send, 0, 0));
  O.InstallHi(O.NewTask(Receive, 0, 0)); O.Loop
END HiAltReadyInvalidTest.
