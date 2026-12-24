MODULE HiSuspendInvalidTest;
  IMPORT MainDebug, O := COberon;
  PROCEDURE High;
  BEGIN O.Suspend(0) END High;
BEGIN O.InstallHi(O.NewTask(High, 0, 0)); O.Loop
END HiSuspendInvalidTest.
