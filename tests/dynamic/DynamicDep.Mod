MODULE DynamicDep;
  IMPORT DynamicHost;
  TYPE Child* = POINTER TO ChildDesc;
    ChildDesc* = RECORD (DynamicHost.LinkDesc) extra*: INTEGER END;
  VAR base*: INTEGER;
  PROCEDURE Create*(VAR p: Child);
  BEGIN NEW(p); ASSERT(p # NIL); p.value := base; p.extra := 17
  END Create;
BEGIN base := 19; DynamicHost.Add(1)
END DynamicDep.
