MODULE Main;
  VAR memoryBusy*: INTEGER;
  PROCEDURE Exit ["pocc_host_exit"](status: INTEGER);
  PROCEDURE Abort*;
  BEGIN Exit(0)
  END Abort;
  PROCEDURE EnterMemory*;
  BEGIN INC(memoryBusy)
  END EnterMemory;
  PROCEDURE LeaveMemory*;
  BEGIN ASSERT(memoryBusy > 0); DEC(memoryBusy)
  END LeaveMemory;
END Main.
