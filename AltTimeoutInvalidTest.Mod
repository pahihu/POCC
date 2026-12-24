MODULE AltTimeoutInvalidTest;
  IMPORT MainDebug, Channels;
  VAR inputs: ARRAY 1 OF Channels.Channel; selected: Channels.Channel;
BEGIN
  Channels.Init(inputs[0]);
  selected := Channels.AltReceive(inputs, -1) (*Expected assertion trap #7.*)
END AltTimeoutInvalidTest.
