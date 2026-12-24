MODULE HiAltInvalidTest;
  IMPORT MainDebug, O := COberon, Channels;
  VAR
    highDesc: O.TaskDesc;
    highStack: ARRAY 256 OF BYTE;
    inputs: ARRAY 1 OF Channels.Channel;
    selected: Channels.Channel;
  PROCEDURE High;
  BEGIN selected := Channels.AltReceive(inputs, 0) END High;
BEGIN
  Channels.Init(inputs[0]);
  O.InstallHi(O.NewTask(highDesc, High, 0, 0), highStack); O.Loop
END HiAltInvalidTest.
