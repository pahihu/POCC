MODULE Main; (*Phu 11.9.26*)
  (*supports Abort/Trap, pluggable AllocProc/ErrorProc*)

  IMPORT SYSTEM;

  TYPE
    Proc* = PROCEDURE;
    AllocProc* = PROCEDURE(VAR ptr: LONGINT; tag: LONGINT);
    ErrorProc* = PROCEDURE(trapno, adr, pos: LONGINT);

  VAR Alloc, Free: AllocProc;
    ReportError: ErrorProc;
    memoryBusy*: INTEGER;
    stackOrg* , stackSize*, MemLim*: INTEGER;

  PROCEDURE* Install*(Padr, at: INTEGER);
  BEGIN SYSTEM.PUT(at, 0E7000000H + (Padr - at) DIV 4 -1)
  END Install;

  PROCEDURE Assign*(P: Proc; at: INTEGER);
  BEGIN Install(SYSTEM.VAL(INTEGER, P), at)
  END Assign;

  PROCEDURE* Abort*;
  BEGIN
    LED(31 + 192);
    REPEAT UNTIL FALSE
  END Abort;

  PROCEDURE Stop(w, adr, pos: LONGINT);
  BEGIN
    ReportError(w, adr, pos);
    LED(w + 192);
    REPEAT UNTIL FALSE
  END Stop;

  PROCEDURE Trap(VAR a: INTEGER; b: INTEGER);
    VAR u, v, w: INTEGER;
  BEGIN u := SYSTEM.REG(15); SYSTEM.GET(u - 4, v); w := v DIV 10H MOD 10H + 1; (*trap number*)
       IF (w =  1) & (Alloc # NIL) THEN w := 0; Alloc(a, b)
    ELSIF (w = 16) & (Free  # NIL) THEN w := 0; Free(a, b)
    END ;
    IF w # 0 THEN
      Stop(w - 1, u - 4, v DIV 100H MOD 10000H) (*address and position*)
    END
  END Trap;

  PROCEDURE* SetAllocFree*(A: AllocProc; F: AllocProc);
  BEGIN Alloc := A; Free := F
  END SetAllocFree;

  PROCEDURE* SetErrorProc*(p: ErrorProc);
  BEGIN ReportError := p
  END SetErrorProc;

  PROCEDURE* EnterMemory*;
  BEGIN INC(memoryBusy)
  END EnterMemory;

  PROCEDURE* LeaveMemory*;
  BEGIN DEC(memoryBusy)
  END LeaveMemory;

  PROCEDURE* EnableINT*;
  BEGIN SYSTEM.LDPSR(1)
  END EnableINT;

  PROCEDURE* DisableINT*;
  BEGIN SYSTEM.LDPSR(0)
  END DisableINT;

  PROCEDURE* EmptyReportError(trapno, adr, pos: LONGINT);
  BEGIN
  END EmptyReportError;

BEGIN
  Install(SYSTEM.ADR(Trap), 20H);  (*install temporary trap*)
  Install(SYSTEM.ADR(Abort), 0H);
  SYSTEM.GET(12, MemLim);
  SYSTEM.GET(24, stackOrg);
  stackSize := 8000H; memoryBusy := 0;
  SYSTEM.PUT( 8, stackOrg - stackSize); (*stack bottom*)

  SetAllocFree(NIL, NIL);
  ReportError := EmptyReportError
END Main.
(* vim:set ts=2 sw=2 et: *)
