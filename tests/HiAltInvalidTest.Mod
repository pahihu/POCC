MODULE HiAltInvalidTest;
  IMPORT MainDebug, O := COberon, Channels;
  VAR inputs: ARRAY 1 OF Channels.Channel;
    selected: Channels.Channel;
  PROCEDURE High;
  BEGIN selected := Channels.AltReceive(inputs, 10) END High;
BEGIN
  Channels.Init(inputs[0]);
  O.InstallHi(O.NewTask(High, 0, 0)); O.Loop
END HiAltInvalidTest.
