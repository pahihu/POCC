MODULE HiAltReadyInvalidTest;
  IMPORT MainDebug, O := COberon, Channels;
  VAR
    sendDesc, receiveDesc: O.TaskDesc;
    sendStack, receiveStack: ARRAY 256 OF BYTE;
    inputs: ARRAY 1 OF Channels.Channel;
    selected: Channels.Channel;
  PROCEDURE Send;
  BEGIN Channels.SendInt(inputs[0], 1) END Send;
  PROCEDURE Receive;
  BEGIN selected := Channels.AltReceive(inputs, 0) END Receive;
BEGIN
  Channels.Init(inputs[0]);
  O.InstallHi(O.NewTask(sendDesc, Send, 0, 0), sendStack);
  O.InstallHi(O.NewTask(receiveDesc, Receive, 0, 0), receiveStack); O.Loop
END HiAltReadyInvalidTest.
