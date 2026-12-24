MODULE WakePreconditionTest;
  IMPORT MainDebug, O := COberon;
  VAR t: O.Task;
  PROCEDURE Dummy;
  BEGIN O.Stop END Dummy;
BEGIN
  t := O.NewTask(Dummy, 0, 0); O.Install(t);
  O.Wake(t) (*Expected ASSERT trap: task is idle, not sleeping.*)
END WakePreconditionTest.
