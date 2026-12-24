MODULE WakePreconditionTest;
  IMPORT MainDebug, O := COberon;
  VAR
    tDesc: O.TaskDesc;
    tStack: ARRAY 256 OF BYTE;
    t: O.Task;
  PROCEDURE Dummy;
  BEGIN O.Stop END Dummy;
BEGIN
  t := O.NewTask(tDesc, Dummy, 0, 0); O.Install(t, tStack);
  O.Wake(t) (*Expected ASSERT trap: task is idle, not sleeping.*)
END WakePreconditionTest.
