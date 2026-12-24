MODULE AltInvalidTest;
  IMPORT MainDebug, Channels;
  VAR channels: ARRAY 2 OF Channels.Channel; selected: Channels.Channel;
BEGIN
  channels[0] := NIL; channels[1] := NIL;
  selected := Channels.AltReceive(channels) (*Expected ASSERT trap #7.*)
END AltInvalidTest.
