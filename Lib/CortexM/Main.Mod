MODULE Main;
  IMPORT SYSTEM;
  CONST Halt = 0F0000000H;
  VAR memoryBusy*: INTEGER;
  
  PROCEDURE Abort*;
  BEGIN SYSTEM.PUT(Halt, 0); REPEAT UNTIL FALSE
  END Abort;

  PROCEDURE EnterMemory*;
  BEGIN INC(memoryBusy)
  END EnterMemory;

  PROCEDURE LeaveMemory*;
  BEGIN ASSERT(memoryBusy > 0); DEC(memoryBusy)
  END LeaveMemory;

  PROCEDURE EnableINT*;
  BEGIN SYSTEM.LDPSR(1)
  END EnableINT;

  PROCEDURE DisableINT*;
  BEGIN SYSTEM.LDPSR(0)
  END DisableINT;
END Main.
